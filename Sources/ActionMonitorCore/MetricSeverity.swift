public enum MetricSeverity: Int, Comparable, Sendable {
    case normal, moderate, high, critical

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Intensity spans 0...1; each ascending severity band starts another quarter of the scale.
public struct MetricLoad: Comparable, Sendable {
    public let severity: MetricSeverity
    public let intensity: Double
    public static let normal = Self(severity: .normal, intensity: 0)

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.severity, lhs.intensity) < (rhs.severity, rhs.intensity)
    }

    public enum Metric: CaseIterable, Sendable {
        case cpu, memory, temperature, cpuPower, gpuPower, systemPower

        @available(*, deprecated, renamed: "cpuPower")
        public static let chipPower = Self.cpuPower
    }

    public static func evaluate(_ metric: Metric, _ value: Double?,
                                profile: MetricThresholdProfile = .current) -> Self {
        guard let value, value.isFinite, value > 0 else { return .normal }
        let limits = profile.limits(for: metric)
        let severity: MetricSeverity
        let lower, upper: Double
        switch value {
        case ..<limits.moderate: (severity, lower, upper) = (.normal, 0, limits.moderate)
        case ..<limits.high: (severity, lower, upper) = (.moderate, limits.moderate, limits.high)
        case ..<limits.critical: (severity, lower, upper) = (.high, limits.high, limits.critical)
        default: (severity, lower, upper) = (.critical, limits.critical, limits.full)
        }
        let progress = min(1, (value - lower) / (upper - lower))
        return Self(severity: severity, intensity: (Double(severity.rawValue) + progress) / 4)
    }

    private func atLeast(_ floor: MetricSeverity) -> Self {
        max(self, Self(severity: floor, intensity: Double(floor.rawValue) / 4))
    }

    public static func memory(_ percent: Double?, pressureLevel: Int?,
                              profile: MetricThresholdProfile = .current) -> Self {
        let usage = evaluate(.memory, percent, profile: profile)
        switch pressureLevel {
        case 2: return usage.atLeast(.high)
        case 4: return usage.atLeast(.critical)
        default: return usage
        }
    }

    public static func temperature(_ celsius: Double?, thermal: ThermalLevel,
                                   profile: MetricThresholdProfile = .current) -> Self {
        let floor: MetricSeverity
        switch thermal {
        case .nominal, .unknown: floor = .normal
        case .fair: floor = .moderate
        case .serious: floor = .high
        case .critical: floor = .critical
        }
        return evaluate(.temperature, celsius, profile: profile).atLeast(floor)
    }

    public static func battery(_ percent: Double?, state: BatteryState?) -> Self {
        guard state == .discharging, let percent, percent.isFinite, (0...100).contains(percent),
              percent < 20 else { return .normal }
        return Self(severity: percent < 10 ? .critical : .high, intensity: 0.5 + (20 - percent) / 40)
    }
}
