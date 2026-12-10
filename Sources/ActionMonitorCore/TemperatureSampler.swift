import CHardwareBridge

final class SMCConnection {
    private let handle = am_smc_open()
    deinit { am_smc_close(handle) }

    func key(_ name: String) -> AMSMCKey? {
        var key = AMSMCKey()
        return am_smc_lookup(handle, name, &key) ? key : nil
    }

    func read(_ key: AMSMCKey) -> Double? {
        var value = 0.0
        return am_smc_read(handle, key, &value) ? value : nil
    }
}

private final class HIDTemperature {
    private let handle = am_hid_open()
    deinit { am_hid_close(handle) }

    func read() -> TemperatureReading? {
        var value = 0.0
        var name = [CChar](repeating: 0, count: 96)
        guard am_hid_hottest(handle, &value, &name, name.count) else { return nil }
        return TemperatureReading(source: .ioHID, celsius: value,
                                  point: name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
    }
}

public final class TemperatureSampler {
    // Exact machine entries take precedence when a model has a different layout.
    private static let modelKeys: [String: [String]] = [:]
    // Candidate identities: https://github.com/exelban/stats/blob/master/Modules/Sensors/values.swift
    // Probe each key; availability varies even within a generation.
    private static let familyKeys = [
        "M1": ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0H", "Tp0T"],
        "M2": ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp1h", "Tp1t"],
        "M3": ["Te05", "Te0L", "Tf04", "Tf09", "Tf0A", "Tf0B"],
        "M5": ["Tp00", "Tp04", "Tp08", "Tp0C", "Tp0O"],
        "M4": ["Te05", "Te09", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y"]
    ]
    private let readSMC: () -> TemperatureReading?
    private let readHID: () -> TemperatureReading?

    public convenience init(topology: HardwareTopology) {
        self.init(topology: topology, smc: SMCConnection())
    }

    convenience init(topology: HardwareTopology, smc: SMCConnection) {
        let family = topology.chip.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let defaults = topology.chip.contains("Intel") ? ["TC0D", "TC0P"] : Self.familyKeys[family] ?? []
        let names = topology.model.flatMap { Self.modelKeys[$0] } ?? defaults
        let keys = names.compactMap { name in smc.key(name).map { (name, $0) } }
        var hid: HIDTemperature?
        self.init(readSMC: {
            var hottest: TemperatureReading?
            for (name, key) in keys {
                guard let value = smc.read(key), (0..<130).contains(value),
                      value > (hottest?.celsius ?? 0) else { continue }
                hottest = TemperatureReading(source: .smc, celsius: value, point: name)
            }
            return hottest
        }, readHID: {
            if hid == nil { hid = HIDTemperature() }
            return hid?.read()
        })
    }

    init(readSMC: @escaping () -> TemperatureReading?, readHID: @escaping () -> TemperatureReading?) {
        self.readSMC = readSMC
        self.readHID = readHID
    }

    public func sample() -> TemperatureReading? { readSMC() ?? readHID() }
}
