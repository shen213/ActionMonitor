import Dispatch

public enum MenuBarStyle: String, CaseIterable, Sendable {
    case icon, cpu, temperature, power, temperatureAndCPU, memory

    public var metrics: Metrics {
        switch self {
        case .icon: []
        case .cpu: .cpu
        case .temperature: .temperature
        case .memory: .memory
        case .power: .cpuPower
        case .temperatureAndCPU: [.temperature, .cpu]
        }
    }
}

public enum PanelInterval: Int, CaseIterable, Sendable {
    case one = 1, two = 2, five = 5
}

public enum SamplingPlan: Equatable, Sendable {
    case idle, panel(PanelInterval), menu(Metrics)

    public init(panelOpen: Bool, style: MenuBarStyle, interval: PanelInterval, asleep: Bool) {
        if asleep { self = .idle }
        else if panelOpen { self = .panel(interval) }
        else if style == .icon { self = .idle }
        else { self = .menu(style.metrics) }
    }

    public var metrics: Metrics {
        switch self {
        case .idle: []
        case .panel: .all
        case .menu(let metrics): metrics
        }
    }

    public var recordsHistory: Bool {
        if case .panel = self { return true }
        return false
    }

    var timing: (seconds: Int, leewayMS: Int)? {
        switch self {
        case .idle: nil
        case .panel(let interval): (interval.rawValue, 150)
        case .menu: (4, 500)
        }
    }
}

/// One main-queue timer. An event already queued when its source is cancelled
/// cannot sample against a newer plan.
@MainActor
public final class SamplingScheduler {
    typealias StartTimer = (Int, Int, @escaping @MainActor () -> Void) -> () -> Void
    private let startTimer: StartTimer
    private var cancelTimer: (() -> Void)?
    private var generation: UInt64 = 0
    public private(set) var plan: SamplingPlan = .idle

    public convenience init() {
        self.init { seconds, leeway, tick in
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now(), repeating: .seconds(seconds), leeway: .milliseconds(leeway))
            timer.setEventHandler { tick() }
            timer.activate()
            return { timer.cancel() }
        }
    }

    init(startTimer: @escaping StartTimer) { self.startTimer = startTimer }

    public func apply(_ next: SamplingPlan, tick: @escaping @MainActor (SamplingPlan) -> Void) {
        guard next != plan else { return }
        generation &+= 1
        cancelTimer?()
        cancelTimer = nil
        plan = next
        guard let timing = next.timing else { return }
        let current = generation
        cancelTimer = startTimer(timing.seconds, timing.leewayMS) { [weak self] in
            guard self?.generation == current else { return }
            tick(next)
        }
    }
}
