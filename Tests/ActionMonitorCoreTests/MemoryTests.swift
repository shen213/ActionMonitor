import Testing
@testable import ActionMonitorCore

@Test func memoryComponentsUseKernelPageSize() {
    for size: UInt32 in [4096, 16384] {
        let page = UInt64(size)
        let reading = MemoryUsageReading(totalBytes: 100 * page, internalPages: 50,
            purgeable: 15, wired: 10, compressed: 5, pageSize: size)
        #expect(reading.appBytes == 35 * page)
        #expect(reading.wiredBytes == 10 * page)
        #expect(reading.compressedBytes == 5 * page)
        #expect(reading.usedBytes == 50 * page)
        #expect(reading.availableBytes == 50 * page)
        #expect(reading.usagePercent == 50)
    }
}

@Test func memoryClampsPurgeableAndUsedTotals() {
    let reading = MemoryUsageReading(totalBytes: 4096, internalPages: 1, purgeable: 2,
                                     wired: 2, compressed: 1, pageSize: 4096)
    #expect(reading.appBytes == 0)
    #expect(reading.usedBytes == reading.totalBytes)
    #expect(reading.availableBytes == 0 && reading.usagePercent == 100)
    let empty = MemoryUsageReading(totalBytes: 0, internalPages: 0, purgeable: 0,
                                   wired: 0, compressed: 0, pageSize: 4096)
    #expect(empty.usagePercent == 0 && empty.usedBytes == 0)
}

@Test func memoryIsSampledOnlyWhenRequested() async {
    let excluded = TelemetryEngine(readMemory: {
        Issue.record("Unexpected memory read")
        return nil
    })
    for style in MenuBarStyle.allCases where style != .memory {
        let plan = SamplingPlan(panelOpen: false, style: style, interval: .one, asleep: false)
        let frame = await excluded.sample(plan.metrics)
        #expect(frame.memory == nil)
    }
    let included = TelemetryEngine(readMemory: {
        MemoryUsageReading(totalBytes: 4096, internalPages: 1, purgeable: 0,
                           wired: 0, compressed: 0, pageSize: 4096)
    })
    let menu = await included.sample(.memory)
    #expect(menu.memory?.usedBytes == 4096)
    #expect(menu.cpu == nil && menu.temperature == nil && menu.power == nil && menu.thermal == nil)
    let panel = await included.sample(.all)
    #expect(panel.memory?.usagePercent == 100)
}
