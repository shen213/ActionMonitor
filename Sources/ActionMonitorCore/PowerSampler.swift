import CHardwareBridge
import Foundation
import IOKit

struct EnergyCounter {
    let count: Int64
    let unit: String

    func watts(since old: Self?, seconds: Double) -> Double? {
        guard let old, unit == old.unit, old.count >= 0, count >= old.count,
              seconds.isFinite, seconds > 0 else { return nil }
        let scale: Double
        switch unit {
        case "nJ": scale = 1e-9
        case "uJ", "µJ", "μJ": scale = 1e-6
        case "mJ": scale = 1e-3
        case "J": scale = 1
        default: return nil
        }
        return Double(count - old.count) * scale / seconds
    }
}

struct EnergySample {
    let time: UInt64
    let cpu, gpu: EnergyCounter?
}

private final class EnergyReader {
    private let handle = am_energy_open()
    deinit { am_energy_close(handle) }

    func read() -> EnergySample? {
        var cpu = AMEnergyCounter(), gpu = AMEnergyCounter()
        guard am_energy_read(handle, &cpu, &gpu) else { return nil }
        let time = DispatchTime.now().uptimeNanoseconds
        func counter(_ raw: inout AMEnergyCounter) -> EnergyCounter? {
            guard raw.count >= 0 else { return nil }
            let unit = withUnsafeBytes(of: &raw.unit) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
            return EnergyCounter(count: raw.count, unit: unit)
        }
        return EnergySample(time: time, cpu: counter(&cpu), gpu: counter(&gpu))
    }
}

struct BatterySample {
    var watts: Double?
    var state: BatteryState?
    var percent: Double?

    static func decode(_ number: (String) -> NSNumber?) -> Self {
        guard number("BatteryInstalled")?.boolValue != false else { return Self() }
        var result = Self()
        if let voltage = number("Voltage")?.doubleValue, voltage > 0,
           let current = number("InstantAmperage") ?? number("Amperage") {
            // Some registry drivers expose signed mA as an unsigned two's-complement number.
            result.watts = voltage * Double(current.int32Value) / 1_000_000
        }
        if number("IsCharging")?.boolValue == true { result.state = .charging }
        else if let ac = number("ExternalConnected")?.boolValue {
            if !ac || (result.watts ?? 0) < 0 { result.state = .discharging }
            else { result.state = number("FullyCharged")?.boolValue == true ? .full : .onExternalPower }
        }
        if let current = number("CurrentCapacity")?.doubleValue,
           let maximum = number("MaxCapacity")?.doubleValue, maximum > 0, (0...maximum).contains(current) {
            result.percent = 100 * current / maximum
        }
        return result
    }
}

private final class BatteryReader {
    private let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    deinit { if service != 0 { IOObjectRelease(service) } }

    func read() -> BatterySample {
        guard service != 0 else { return BatterySample() }
        return BatterySample.decode { registryProperty(service, $0) as? NSNumber }
    }
}

final class EnergyRateSampler {
    private let readEnergy: () -> EnergySample?
    private var previous: EnergySample?

    convenience init() { self.init(readEnergy: EnergyReader().read) }
    init(readEnergy: @escaping () -> EnergySample?) { self.readEnergy = readEnergy }

    func resetBaseline() { previous = nil }

    func sample() -> (cpu: Double?, gpu: Double?) {
        let next = readEnergy()
        defer { previous = next }
        guard let next, let previous, next.time > previous.time else { return (nil, nil) }
        let seconds = Double(next.time - previous.time) / 1e9
        return (next.cpu?.watts(since: previous.cpu, seconds: seconds),
                next.gpu?.watts(since: previous.gpu, seconds: seconds))
    }
}

public final class PowerSampler {
    private let energy: EnergyRateSampler
    private let readSystem: () -> Double?
    private let readBattery: () -> BatterySample

    public convenience init() { self.init(smc: SMCConnection(), energy: EnergyRateSampler()) }

    convenience init(smc: SMCConnection, energy: EnergyRateSampler) {
        let battery = BatteryReader(), pstr = smc.key("PSTR")
        self.init(energy: energy, readSystem: {
            guard let pstr, let value = smc.read(pstr), value > 0 else { return nil }
            return value
        }, readBattery: battery.read)
    }

    convenience init(readEnergy: @escaping () -> EnergySample?, readSystem: @escaping () -> Double?,
                     readBattery: @escaping () -> BatterySample) {
        self.init(energy: EnergyRateSampler(readEnergy: readEnergy), readSystem: readSystem, readBattery: readBattery)
    }

    private init(energy: EnergyRateSampler, readSystem: @escaping () -> Double?,
                 readBattery: @escaping () -> BatterySample) {
        self.energy = energy
        self.readSystem = readSystem
        self.readBattery = readBattery
    }

    public func resetBaseline() { energy.resetBaseline() }

    public func sample() -> PowerReading {
        let rates = energy.sample(), battery = readBattery()
        return PowerReading(cpuWatts: rates.cpu, gpuWatts: rates.gpu, systemWatts: readSystem(),
                            batteryWatts: battery.watts, batteryState: battery.state, batteryPercent: battery.percent)
    }
}
