/// Static hardware characteristics, shared by all samples in a process.
public struct MetricThresholdProfile: Sendable {
    public enum ChipTier: Sendable {
        case appleSiliconAir, appleSiliconBase, appleSiliconPro, appleSiliconMaxUltra, intel

        // Recent fanless notebooks use opaque hw.model identifiers.
        // https://support.apple.com/en-us/102869
        private static let fanlessModels: Set<String> = [
            "MacBookAir10,1", "Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13",
            "Mac16,12", "Mac16,13", "Mac17,3", "Mac17,4", "Mac17,5" // Includes MacBook Neo.
        ]

        static func identify(chip: String, model: String?) -> Self {
            let brand = chip.lowercased()
            if brand.contains("intel") { return .intel }
            if let model, fanlessModels.contains(model) ||
                (brand.contains("apple") && model.filter({ !$0.isWhitespace }).hasPrefix("MacBookAir")) {
                return .appleSiliconAir
            }
            // A MacBook Pro can have a base chip. Only the CPU brand determines the SoC tier.
            let words = brand.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            if words.contains("max") || words.contains("ultra") { return .appleSiliconMaxUltra }
            if words.contains("pro") { return .appleSiliconPro }
            return .appleSiliconBase
        }
    }

    public static let current: Self = {
        let topology = TopologyProvider.current
        return Self(chip: topology.chip, model: topology.model,
                    coreCount: topology.physicalCores ?? topology.logicalCPUs,
                    memoryBytes: MemoryUsageSampler.totalBytes)
    }()

    public let chipTier: ChipTier
    typealias Limits = (moderate: Double, high: Double, critical: Double, full: Double)
    private let cpu, memory, temperature, cpuPower, gpuPower, systemPower: Limits

    public init(chip: String, model: String?, coreCount: Int, memoryBytes: UInt64?) {
        chipTier = ChipTier.identify(chip: chip, model: model)
        switch coreCount {
        case 1...8: cpu = (35, 65, 82, 100)
        case 17...: cpu = (45, 75, 88, 100)
        default: cpu = (40, 70, 85, 100)
        }

        let gib: UInt64 = 1 << 30
        switch memoryBytes ?? 0 {
        case 0: memory = (60, 75, 88, 100)
        case ...(8 * gib): memory = (72, 84, 92, 100)
        case ...(16 * gib): memory = (65, 78, 89, 100)
        case ...(32 * gib): memory = (60, 75, 88, 100)
        default: memory = (55, 72, 86, 100)
        }

        switch chipTier {
        case .appleSiliconAir, .appleSiliconBase:
            temperature = chipTier == .appleSiliconAir ? (52, 68, 82, 110) : (58, 75, 88, 110)
            cpuPower = (6, 12, 18, 60)
            gpuPower = (5, 10, 15, 60)
            systemPower = (12, 22, 32, 100)
        case .appleSiliconPro:
            temperature = (58, 75, 88, 110)
            cpuPower = (10, 20, 32, 60)
            gpuPower = (10, 20, 32, 60)
            systemPower = (18, 35, 55, 100)
        case .appleSiliconMaxUltra:
            temperature = (58, 75, 88, 110)
            cpuPower = (15, 30, 48, 60)
            gpuPower = (15, 35, 55, 60)
            systemPower = (25, 50, 80, 100)
        case .intel:
            temperature = (65, 80, 92, 110)
            cpuPower = (15, 30, 45, 60)
            gpuPower = (15, 30, 45, 60)
            systemPower = (25, 48, 75, 100)
        }
    }

    func limits(for metric: MetricLoad.Metric) -> Limits {
        switch metric {
        case .cpu: cpu
        case .memory: memory
        case .temperature: temperature
        case .cpuPower: cpuPower
        case .gpuPower: gpuPower
        case .systemPower: systemPower
        }
    }
}
