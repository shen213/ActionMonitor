import ActionMonitorCore
import SwiftUI

extension MenuBarStyle {
    var labelKey: L10n {
        switch self {
        case .icon: .icon
        case .cpu: .cpuUsage
        case .temperature: .cpuTemp
        case .memory: .memoryPercent
        case .power: .cpuPower
        case .temperatureAndCPU: .combined
        }
    }

    func title(frame: TelemetryFrame?) -> String {
        let cpu = display(frame?.cpu?.totalPercent, digits: 0) + "%"
        let temp = display(frame?.temperature?.celsius, digits: 0) + "°"
        switch self {
        case .icon: return ""
        case .memory: return display(frame?.memory?.usagePercent, digits: 0) + "%"
        case .cpu: return cpu
        case .temperature: return temp
        case .power: return display(frame?.power?.cpuWatts, digits: 1) + " W"
        case .temperatureAndCPU: return "\(temp) · \(cpu)"
        }
    }
}

func memoryGB(_ bytes: UInt64?) -> String {
    display(bytes.map { Double($0) / 1_073_741_824 })
}

func display(_ value: Double?, digits: Int = 1) -> String {
    value?.formatted(.number.precision(.fractionLength(digits))) ?? "—"
}

@MainActor
final class MonitorModel: ObservableObject {
    private let engine = TelemetryEngine()
    private let scheduler = SamplingScheduler()
    private let defaults: UserDefaults
    var topology: HardwareTopology { engine.topology }

    @Published var language: AppLanguage {
        didSet { language.save(to: defaults) }
    }

    @Published var style: MenuBarStyle {
        didSet {
            guard style != oldValue else { return }
            defaults.set(style.rawValue, forKey: "menuStyle")
            reconfigure()
            onTitleChange?(style, style.title(frame: latest))
        }
    }
    @Published var interval: PanelInterval {
        didSet {
            defaults.set(interval.rawValue, forKey: "panelSeconds")
            reconfigure()
        }
    }
    @Published private(set) var frame: TelemetryFrame?
    @Published private(set) var history = RingBuffer<Double?>(capacity: 60)
    @Published var showingSettings = false
    var onTitleChange: ((MenuBarStyle, String) -> Void)?

    private var latest: TelemetryFrame?
    private var panelOpen = false, asleep = false
    private var work: Task<Void, Never>?
    private var sampling = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = AppLanguage.load(from: defaults)
        style = defaults.string(forKey: "menuStyle").flatMap(MenuBarStyle.init(rawValue:)) ?? .icon
        interval = PanelInterval(rawValue: defaults.integer(forKey: "panelSeconds")) ?? .one
    }

    func start() { reconfigure() }

    func setPanelOpen(_ open: Bool) {
        panelOpen = open
        if !open { showingSettings = false }
        reconfigure()
    }

    func setAsleep(_ value: Bool) {
        guard asleep != value else { return }
        asleep = value
        reconfigure(waking: !value)
    }

    private func reconfigure(waking: Bool = false) {
        let old = scheduler.plan
        let next = SamplingPlan(panelOpen: panelOpen, style: style, interval: interval, asleep: asleep)
        guard next != old || waking else { return }
        work?.cancel()
        sampling = false
        if waking || old.recordsHistory != next.recordsHistory {
            if let last = history.last, last != nil { history.append(nil) }
            frame = nil
        }
        if next == .idle || waking {
            latest = nil
            onTitleChange?(style, style.title(frame: nil))
            let pending = work
            work = Task {
                await pending?.value
                await engine.resetBaseline()
            }
        }
        scheduler.apply(next) { [weak self] in self?.sample($0) }
    }

    private func sample(_ plan: SamplingPlan) {
        guard !sampling else { return }
        sampling = true
        let pending = work
        work = Task { [weak self] in
            // Serialize mode changes, outstanding reads, and sleep/wake resets.
            await pending?.value
            guard let self, !Task.isCancelled else { return }
            let result = await engine.sample(plan.metrics)
            guard !Task.isCancelled else { return }
            latest = result
            if plan.recordsHistory {
                history.append(result.cpu?.totalPercent)
                frame = result
            }
            onTitleChange?(style, style.title(frame: result))
            sampling = false
            work = nil
        }
    }
}
