import Testing
@testable import ActionMonitorCore

@Test func selectPlanFromVisibilityPreferencesAndSleep() {
    for style in MenuBarStyle.allCases {
        for interval in PanelInterval.allCases {
            let open = SamplingPlan(panelOpen: true, style: style, interval: interval, asleep: false)
            #expect(open == .panel(interval))
            #expect(open.metrics == .all)
            #expect(open.timing?.seconds == interval.rawValue)
            #expect(open.timing?.leewayMS == 150)
            for visible in [true, false] {
                let sleep = SamplingPlan(panelOpen: visible, style: style, interval: interval, asleep: true)
                #expect(sleep == .idle)
                #expect(sleep.timing == nil)
            }
        }
    }
}

@Test func closedPanelRequestsOnlyDisplayedSources() {
    let modes: [(MenuBarStyle, Metrics)] = [
        (.icon, []), (.cpu, .cpu), (.temperature, .temperature), (.power, .cpuPower),
        (.temperatureAndCPU, [.cpu, .temperature]), (.memory, .memory)
    ]
    for (style, metrics) in modes {
        let plan = SamplingPlan(panelOpen: false, style: style, interval: .two, asleep: false)
        #expect(plan.metrics == metrics)
        if style == .icon { #expect(plan == .idle) }
        else {
            #expect(plan == .menu(metrics))
            #expect(plan.timing?.seconds == 4)
            #expect(plan.timing?.leewayMS == 500)
        }
    }
}

@MainActor
private final class ManualTimer {
    var active: (@MainActor () -> Void)?
    var starts = 0, stops = 0

    func start(seconds: Int, leeway: Int, tick: @escaping @MainActor () -> Void) -> () -> Void {
        #expect(active == nil)
        starts += 1
        active = tick
        return {
            self.active = nil
            self.stops += 1
        }
    }
}

@Test @MainActor func idleCancelsTimerAndRejectsQueuedCallbacks() throws {
    let timer = ManualTimer()
    let scheduler = SamplingScheduler(startTimer: timer.start)
    var samples: [Metrics] = []
    let record: @MainActor (SamplingPlan) -> Void = { samples.append($0.metrics) }

    scheduler.apply(.idle, tick: record)
    #expect(timer.starts == 0)
    scheduler.apply(.panel(.one), tick: record)
    let stalePanel = try #require(timer.active)
    stalePanel()
    scheduler.apply(.menu(.cpu), tick: record)
    stalePanel()
    let staleMenu = try #require(timer.active)
    staleMenu()
    scheduler.apply(.menu(.cpu), tick: record)
    #expect(timer.starts == 2)

    scheduler.apply(.idle, tick: record)
    for _ in 0..<120 {
        timer.active?()
        staleMenu()
    }
    #expect(timer.active == nil)
    #expect(timer.starts == timer.stops)
    #expect(samples == [.all, .cpu])

    scheduler.apply(.panel(.five), tick: record)
    stalePanel()
    timer.active?()
    #expect(samples == [.all, .cpu, .all])
    scheduler.apply(.idle, tick: record)
}

@Test func cpuPowerModeLeavesSystemAndBatteryUnrequested() async throws {
    let engine = TelemetryEngine()
    let frame = await engine.sample(.cpuPower)
    let power = try #require(frame.power)
    #expect(power.systemWatts == nil && power.batteryWatts == nil && power.batteryState == nil)
    #expect(power.gpuWatts == nil && frame.cpu == nil && frame.temperature == nil && frame.thermal == nil)
}
