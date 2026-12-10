import Foundation
import Testing
@testable import ActionMonitorCore

private let levels = [
    PerformanceLevel(name: "Super", physicalCores: 1, logicalCPUs: 1),
    PerformanceLevel(name: "Efficiency", physicalCores: 1, logicalCPUs: 1)
]

private func ticks(_ user: UInt32, _ idle: UInt32) -> CPUTicks {
    CPUTicks(user: user, system: 0, idle: idle, nice: 0)
}

@Test func topologyValidatesIDsAndLevelCounts() {
    func groups(_ nodes: [(Int, String)]) -> CoreGroups? {
        TopologyProvider.verifiedGroups(count: 2, levels: levels, nodes: nodes)
    }
    #expect(groups([(1, "P"), (0, "E")])?.efficiencyIDs == [0])
    #expect(groups([(0, "P"), (0, "E")]) == nil)
    #expect(groups([(0, "P"), (2, "E")]) == nil)
    #expect(groups([(0, "P"), (1, "P")]) == nil)
    #expect(groups([(0, "P"), (1, "?")]) == nil)
}

@Test func cpuUsesWeightedTicksAndResets() throws {
    let groups = TopologyProvider.verifiedGroups(count: 2, levels: levels, nodes: [(0, "E"), (1, "P")])
    let topology = HardwareTopology(chip: "Test", model: nil, physicalCores: 2,
                                    logicalCPUs: 2, levels: levels, groups: groups)
    var frame = [ticks(100, 100), ticks(100, 100)]
    let sampler = CPUUsageSampler(topology: topology) { frame }
    #expect(sampler.sample() == nil)
    frame = [ticks(105, 115), CPUTicks(user: 130, system: 20, idle: 120, nice: 10)]
    let result = try #require(sampler.sample())
    #expect(result.totalPercent == 65)
    #expect(result.efficiencyPercent == 25)
    #expect(result.performancePercent == 75)
    #expect(sampler.sample() == nil) // No ticks elapsed.
    sampler.resetBaseline()
    frame = [ticks(0, 0), ticks(0, 0)]
    #expect(sampler.sample() == nil)
    frame = [ticks(1, 0)] // CPU count changed.
    #expect(sampler.sample() == nil)
    frame = [ticks(2, 0)]
    let resized = try #require(sampler.sample())
    #expect(resized.totalPercent == 100)
    #expect(resized.performancePercent == nil)
}

@Test func cpuHandlesCounterWrapAndMissingFrames() {
    let topology = HardwareTopology(chip: "Test", model: nil, physicalCores: nil,
                                    logicalCPUs: 1, levels: [], groups: nil)
    var frame: [CPUTicks]? = [ticks(.max, 0)]
    let sampler = CPUUsageSampler(topology: topology) { frame }
    #expect(sampler.sample() == nil)
    frame = [ticks(0, 1)]
    #expect(sampler.sample()?.totalPercent == 50)
    frame = nil
    #expect(sampler.sample() == nil)
    frame = [ticks(42, 16)]
    #expect(sampler.sample() == nil)
}

@Test func energyUnitsAndDiscontinuities() {
    let units: [(String, Int64)] = [("nJ", 1_000_000_000), ("uJ", 1_000_000), ("µJ", 1_000_000),
                                    ("μJ", 1_000_000), ("mJ", 1_000), ("J", 1)]
    for (unit, count) in units {
        let old = EnergyCounter(count: 19, unit: unit)
        let new = EnergyCounter(count: 19 + count, unit: unit)
        #expect(new.watts(since: old, seconds: 0.5) == 2)
        #expect(old.watts(since: new, seconds: 1) == nil)
        #expect(new.watts(since: old, seconds: 0) == nil)
    }
    let unknown = EnergyCounter(count: 3, unit: "W")
    #expect(unknown.watts(since: unknown, seconds: 1) == nil)
    #expect(EnergyCounter(count: 4, unit: "J").watts(since: unknown, seconds: 1) == nil)
}

@Test func powerSeparatesInstantaneousAndDeltaValues() {
    var time: UInt64 = 1, count: Int64 = 100
    let sampler = PowerSampler(readEnergy: {
        EnergySample(time: time, cpu: EnergyCounter(count: count, unit: "mJ"), gpu: nil)
    }, readSystem: { 7.2 }, readBattery: { BatterySample(watts: 0, state: .full, percent: 100) })
    let first = sampler.sample()
    #expect(first.cpuWatts == nil)
    #expect(first.systemWatts == 7.2)
    #expect(first.batteryWatts == 0)
    time += 2_000_000_000
    count += 3000
    let second = sampler.sample()
    #expect(second.cpuWatts == 1.5)
    #expect(second.gpuWatts == nil)
    sampler.resetBaseline()
    #expect(sampler.sample().cpuWatts == nil)
}

@Test func batteryPreservesSignedCurrentAndChargeLevel() {
    let fields: [String: NSNumber] = ["Voltage": 12_000, "Amperage": NSNumber(value: UInt32.max - 999),
                                      "ExternalConnected": false, "CurrentCapacity": 32, "MaxCapacity": 80]
    let battery = BatterySample.decode { fields[$0] }
    #expect(battery.watts == -12)
    #expect(battery.state == .discharging)
    #expect(battery.percent == 40)
}

@Test func ringPreservesGapsAfterOverflow() {
    var ring = RingBuffer<Double?>(capacity: 3)
    #expect(ring.isEmpty)
    for value in [1.0, nil, 2.0, nil] { ring.append(value) }
    #expect(Array(ring) == [nil, 2, nil])
    ring.append(3)
    #expect(Array(ring) == [2, nil, 3])
}

@Test func missingSensorsDegradeIndependently() {
    let temperature = TemperatureSampler(readSMC: { nil }, readHID: { nil })
    #expect(temperature.sample() == nil)
    let power = PowerSampler(readEnergy: { nil }, readSystem: { nil }, readBattery: { BatterySample() })
    let reading = power.sample()
    #expect(reading.cpuWatts == nil && reading.gpuWatts == nil && reading.systemWatts == nil)
    #expect(reading.batteryWatts == nil && reading.batteryState == nil && reading.batteryPercent == nil)
}

@Test func temperatureFallsBackOnlyWhenNeeded() {
    var primary: TemperatureReading? = TemperatureReading(source: .smc, celsius: 41, point: "Tp00")
    var fallbackCalls = 0
    let sampler = TemperatureSampler(readSMC: { primary }, readHID: {
        fallbackCalls += 1
        return TemperatureReading(source: .ioHID, celsius: 39, point: "pACC MTR Temp Sensor0")
    })
    #expect(sampler.sample()?.source == .smc)
    #expect(fallbackCalls == 0)
    primary = nil
    #expect(sampler.sample()?.source == .ioHID)
    #expect(fallbackCalls == 1)
}

@Test func engineSupportsSelectiveSamplingAndReentry() async {
    let engine = TelemetryEngine()
    let first = await engine.sample(.cpu)
    #expect(first.cpu == nil && first.power == nil && first.temperature == nil && first.thermal == nil)
    let thermal = await engine.sample(.thermal)
    #expect(thermal.thermal != nil && thermal.cpu == nil && thermal.power == nil)
    let resumed = await engine.sample(.cpu)
    #expect(resumed.cpu == nil)
    await engine.resetBaseline()
    let empty = await engine.sample([])
    #expect(empty.cpu == nil && empty.power == nil && empty.temperature == nil && empty.thermal == nil)
}
