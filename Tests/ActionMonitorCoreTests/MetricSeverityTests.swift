import Testing
@testable import ActionMonitorCore

private let air = MetricThresholdProfile(chip: "Apple M1", model: "MacBookAir10,1", coreCount: 8, memoryBytes: 8 << 30)
private let base = MetricThresholdProfile(chip: "Apple M5", model: "MacBookPro", coreCount: 10, memoryBytes: 16 << 30)
private let pro = MetricThresholdProfile(chip: "Apple M5 Pro", model: nil, coreCount: 16, memoryBytes: 16 << 30)
private let maxChip = MetricThresholdProfile(chip: "Apple M1 Max", model: nil, coreCount: 10, memoryBytes: 32 << 30)
private let ultra = MetricThresholdProfile(chip: "Apple M2 Ultra", model: nil, coreCount: 24, memoryBytes: 64 << 30)
private let intel = MetricThresholdProfile(chip: "Intel(R) Core(TM) i9", model: "MacBookPro16,1", coreCount: 8, memoryBytes: 64 << 30)

private func checkBounds(_ profile: MetricThresholdProfile, _ metric: MetricLoad.Metric,
                         _ moderate: Double, _ high: Double, _ critical: Double) {
    func severity(_ value: Double) -> MetricSeverity {
        MetricLoad.evaluate(metric, value, profile: profile).severity
    }
    #expect(severity(moderate.nextDown) == .normal)
    #expect(severity(moderate) == .moderate)
    #expect(severity(high.nextDown) == .moderate)
    #expect(severity(high) == .high)
    #expect(severity(critical.nextDown) == .high)
    #expect(severity(critical) == .critical)
}

@Test func metricThresholdsIncludeTheirLowerBounds() {
    checkBounds(air, .cpu, 35, 65, 82)
    checkBounds(pro, .cpu, 40, 70, 85)
    checkBounds(ultra, .cpu, 45, 75, 88)
    checkBounds(air, .memory, 72, 84, 92)
    checkBounds(base, .memory, 65, 78, 89)
    checkBounds(maxChip, .memory, 60, 75, 88)
    checkBounds(ultra, .memory, 55, 72, 86)
    checkBounds(air, .temperature, 52, 68, 82)
    for profile in [base, pro, maxChip, ultra] {
        checkBounds(profile, .temperature, 58, 75, 88)
    }
    checkBounds(intel, .temperature, 65, 80, 92)
}

@Test func powerBoundariesFollowChipTierAndChannel() {
    for profile in [air, base] {
        checkBounds(profile, .cpuPower, 6, 12, 18)
        checkBounds(profile, .gpuPower, 5, 10, 15)
        checkBounds(profile, .systemPower, 12, 22, 32)
    }
    for metric in [MetricLoad.Metric.cpuPower, .gpuPower] {
        checkBounds(pro, metric, 10, 20, 32)
        checkBounds(intel, metric, 15, 30, 45)
    }
    checkBounds(pro, .systemPower, 18, 35, 55)
    checkBounds(intel, .systemPower, 25, 48, 75)
    for profile in [maxChip, ultra] {
        checkBounds(profile, .cpuPower, 15, 30, 48)
        checkBounds(profile, .gpuPower, 15, 35, 55)
        checkBounds(profile, .systemPower, 25, 50, 80)
    }
}

@Test func sameReadingsVaryAcrossDevices() {
    func levels(_ metric: MetricLoad.Metric, _ value: Double) -> [MetricSeverity] {
        [air, base, pro, maxChip, ultra, intel].map { MetricLoad.evaluate(metric, value, profile: $0).severity }
    }
    #expect(levels(.cpu, 42) == [.moderate, .moderate, .moderate, .moderate, .normal, .moderate])
    #expect(levels(.memory, 76) == [.moderate, .moderate, .moderate, .high, .high, .high])
    #expect(levels(.temperature, 83) == [.critical, .high, .high, .high, .high, .high])
    #expect(levels(.temperature, 61) == [.moderate, .moderate, .moderate, .moderate, .moderate, .normal])
    #expect(levels(.cpuPower, 20) == [.critical, .critical, .high, .moderate, .moderate, .moderate])
}

@Test func fanlessModelsAndUnknownHardware() {
    for model in ["Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13", "Mac16,12", "Mac16,13", "Mac17,3", "Mac17,4"] {
        #expect(MetricThresholdProfile.ChipTier.identify(chip: "Apple M5", model: model) == .appleSiliconAir)
    }
    #expect(MetricThresholdProfile.ChipTier.identify(chip: "Apple A18 Pro", model: "Mac17,5") == .appleSiliconAir)
    #expect(MetricThresholdProfile.ChipTier.identify(chip: "Intel", model: "MacBookAir9,1") == .intel)
    #expect(base.chipTier == .appleSiliconBase)
    #expect(pro.chipTier == .appleSiliconPro)
    #expect(maxChip.chipTier == .appleSiliconMaxUltra)
    let missing = MetricThresholdProfile(chip: "Unknown CPU", model: nil, coreCount: 0, memoryBytes: nil)
    #expect(missing.chipTier == .appleSiliconBase)
    checkBounds(missing, .cpu, 40, 70, 85)
    checkBounds(missing, .memory, 60, 75, 88)
}

@Test func memoryPressureCanOnlyRaiseSeverity() {
    for level: Int? in [nil, 1, 7] {
        #expect(MetricLoad.memory(70, pressureLevel: level, profile: air).severity == .normal)
    }
    #expect(MetricLoad.memory(70, pressureLevel: 2, profile: air).severity == .high)
    #expect(MetricLoad.memory(70, pressureLevel: 4, profile: air).severity == .critical)
    for level in [2, 4] {
        #expect(MetricLoad.memory(95, pressureLevel: level, profile: air) == MetricLoad.evaluate(.memory, 95, profile: air))
    }
}

@Test(arguments: [air, base, pro, maxChip, ultra, intel])
func intensitiesRiseContinuouslyAndSaturate(profile: MetricThresholdProfile) {
    for metric in MetricLoad.Metric.allCases {
        var previous = MetricLoad.normal
        for step in 1...1800 {
            let current = MetricLoad.evaluate(metric, Double(step) / 10, profile: profile)
            #expect(current >= previous)
            #expect(current.intensity >= previous.intensity && current.intensity <= 1)
            #expect(current.intensity - previous.intensity < 0.01)
            if previous.intensity < 1 { #expect(current.intensity > previous.intensity) }
            previous = current
        }
        #expect(previous.intensity == 1)
        for invalid: Double? in [nil, .nan, .infinity, -1] {
            #expect(MetricLoad.evaluate(metric, invalid, profile: profile) == .normal)
        }
    }
}

@Test func temperatureUsesHigherOfSensorAndSystemState() {
    #expect(MetricLoad.temperature(40, thermal: .fair).severity == .moderate)
    #expect(MetricLoad.temperature(nil, thermal: .serious).severity == .high)
    #expect(MetricLoad.temperature(60, thermal: .critical).severity == .critical)
    #expect(MetricLoad.temperature(95, thermal: .nominal) == MetricLoad.evaluate(.temperature, 95))
    #expect(MetricLoad.temperature(nil, thermal: .unknown) == .normal)
}

@Test func lowBatteryHighlightsOnlyWhileDischarging() {
    #expect(MetricLoad.battery(20, state: .discharging).severity == .normal)
    #expect(MetricLoad.battery(Double(20).nextDown, state: .discharging).severity == .high)
    #expect(MetricLoad.battery(10, state: .discharging).severity == .high)
    #expect(MetricLoad.battery(Double(10).nextDown, state: .discharging).severity == .critical)
    #expect(MetricLoad.battery(5, state: .discharging).intensity > MetricLoad.battery(10, state: .discharging).intensity)
    #expect(MetricLoad.battery(0, state: .discharging).intensity == 1)
    for state: BatteryState? in [nil, .charging, .onExternalPower, .full] {
        #expect(MetricLoad.battery(5, state: state) == .normal)
    }
    #expect(MetricLoad.battery(nil, state: .discharging) == .normal)
}
