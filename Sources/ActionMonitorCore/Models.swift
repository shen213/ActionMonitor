import Foundation

public struct PerformanceLevel: Sendable {
    public let name: String
    public let physicalCores: Int
    public let logicalCPUs: Int
}

public struct CoreGroups: Sendable {
    public let performanceIDs: [Int]
    public let efficiencyIDs: [Int]
}

public struct HardwareTopology: Sendable {
    public let chip: String
    public let model: String?
    public let physicalCores: Int?
    public let logicalCPUs: Int
    public let levels: [PerformanceLevel]
    public let groups: CoreGroups?
}

public struct CPUUsageReading: Sendable {
    public let totalPercent: Double
    public let performancePercent: Double?
    public let efficiencyPercent: Double?
}

public struct TemperatureReading: Sendable {
    public enum Source: String, Sendable { case smc = "SMC", ioHID = "IOHID" }
    public let source: Source
    public let celsius: Double
    /// Name of the hottest valid CPU sensor in this sample.
    public let point: String
}

public enum BatteryState: String, Sendable { case charging, discharging, onExternalPower, full }

public struct PowerReading: Sendable {
    public let cpuWatts: Double?
    public let gpuWatts: Double?
    /// SMC PSTR, when available.
    public let systemWatts: Double?
    /// Net power at the battery. Positive into the battery, negative out.
    public let batteryWatts: Double?
    public let batteryState: BatteryState?
    public let batteryPercent: Double?
}

public enum ThermalLevel: String, Sendable {
    case nominal, fair, serious, critical, unknown

    static var current: Self {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .unknown
        }
    }
}

/// Bounded history in chronological order. An Optional element records a real gap.
public struct RingBuffer<Element>: RandomAccessCollection {
    private var storage: [Element] = []
    private let capacity: Int
    private var oldest = 0

    public init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        storage.reserveCapacity(capacity)
    }

    public var startIndex: Int { 0 }
    public var endIndex: Int { storage.count }

    public subscript(index: Int) -> Element {
        precondition(indices.contains(index))
        return storage[(oldest + index) % capacity]
    }

    public mutating func append(_ value: Element) {
        if storage.count < capacity {
            storage.append(value)
        } else {
            storage[oldest] = value
            oldest = (oldest + 1) % capacity
        }
    }
}
