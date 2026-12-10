import ActionMonitorCore
import AppKit
import SwiftUI

extension ThermalLevel {
    fileprivate var key: L10n {
        switch self {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        case .unknown: .unknown
        }
    }

    fileprivate var color: Color {
        switch self {
        case .nominal: .green
        case .fair: .yellow
        case .serious: .orange
        case .critical: .red
        case .unknown: .secondary
        }
    }
}

struct MonitorPanel: View {
    @ObservedObject var model: MonitorModel
    @ObservedObject var login: LoginItemModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lang: AppLanguage { model.language }
    private var thermal: ThermalLevel { model.frame?.thermal ?? .unknown }
    private var topologyLabel: String {
        let topology = model.topology
        let count = topology.physicalCores.map { lang.text(.coreCount, String($0)) } ?? lang.text(.threadCount, String(topology.logicalCPUs))
        let levels = topology.levels.map { "\($0.physicalCores) \(lang.coreName($0.name))" }.joined(separator: " + ")
        return levels.isEmpty ? count : "\(count) · \(levels)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Text(model.topology.chip).font(.title2.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 4)
                Text(lang.text(thermal.key)).font(.caption.weight(.medium)).foregroundStyle(thermal.color)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(thermal.color.opacity(0.12), in: Capsule())
                    .accessibilityLabel(lang.text(.thermal, lang.text(thermal.key)))
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { model.showingSettings.toggle() }
                } label: {
                    Image(systemName: model.showingSettings ? "chart.xyaxis.line" : "gearshape")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help(lang.text(model.showingSettings ? .back : .settings))
                .accessibilityLabel(lang.text(model.showingSettings ? .back : .settings))
            }
            Text(topologyLabel).font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(.quaternary.opacity(0.6), in: Capsule())
            if model.showingSettings {
                SettingsPanel(model: model, login: login).transition(.opacity)
            } else {
                VStack(spacing: 8) {
                    cpuCard
                    memoryCard
                    temperatureCard
                    powerCard
                }
                .transition(.opacity)
            }
            Divider()
            HStack {
                Image(systemName: "clock").foregroundStyle(.secondary)
                Text(lang.text(.cadence, String(model.interval.rawValue))).foregroundStyle(.secondary)
                Spacer()
                Button(lang.text(.quit)) { NSApp.terminate(nil) }.buttonStyle(.link)
            }.font(.caption)
        }
        .monospacedDigit()
        .padding(14)
        .frame(width: 336)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial)
    }

    private var cpuCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(lang.text(.cpuUsage)).font(.headline)
                Spacer()
                Text(display(model.frame?.cpu?.totalPercent) + "%").font(.system(size: 26, weight: .medium))
            }
            CPUHistory(history: model.history)
                .accessibilityLabel(lang.text(.history)).frame(height: 43)
            if model.topology.groups != nil {
                HStack(spacing: 14) {
                    groupBar(model.topology.levels.first { $0.name != "Efficiency" }?.name ?? "P",
                             model.frame?.cpu?.performancePercent, .blue)
                    groupBar("Efficiency", model.frame?.cpu?.efficiencyPercent, .teal)
                }
            }
        }.panelCard()
    }

    private func groupBar(_ name: String, _ percent: Double?, _ color: Color) -> some View {
        VStack(spacing: 3) {
            HStack {
                Text(lang.coreName(name))
                Spacer()
                Text(display(percent, digits: 0) + "%")
            }.font(.caption2).foregroundStyle(.secondary)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(color).frame(width: proxy.size.width * (percent ?? 0) / 100)
                }
            }.frame(height: 3)
        }
    }

    private var memoryCard: some View {
        let memory = model.frame?.memory
        let percent = memory?.usagePercent ?? 0
        let color: Color = percent >= 90 ? .red : (percent >= 80 ? .orange : .teal)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(lang.text(.memory)).font(.headline)
                Spacer()
                Text(display(memory?.usagePercent) + "%").foregroundStyle(.secondary)
            }
            Text("\(memoryGB(memory?.usedBytes)) / \(memoryGB(memory?.totalBytes)) GB")
                .font(.system(size: 22, weight: .medium))
            ProgressView(value: percent, total: 100).tint(color)
                .accessibilityLabel(lang.text(.memoryPercent))
            Text(lang.text(.available, memoryGB(memory?.availableBytes))).font(.caption).foregroundStyle(.secondary)
        }.panelCard()
        .help(memory.map {
            "\(lang.text(.appMemory)) \(memoryGB($0.appBytes)) GB · \(lang.text(.wired)) \(memoryGB($0.wiredBytes)) GB · \(lang.text(.compressed)) \(memoryGB($0.compressedBytes)) GB"
        } ?? lang.text(.unavailable))
    }

    private var temperatureCard: some View {
        let reading = model.frame?.temperature
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(reading == nil ? .secondary : thermal.color).frame(width: 7, height: 7)
                    Text(lang.text(.cpuTemp)).font(.headline)
                }
                if reading == nil {
                    Text(lang.text(.unavailable)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(display(reading?.celsius) + " °C").font(.system(size: 23, weight: .medium))
        }.panelCard()
    }

    private var powerCard: some View {
        let power = model.frame?.power
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(lang.text(.power)).font(.headline)
                Spacer()
                if let gpu = power?.gpuWatts {
                    Text("GPU \(display(gpu, digits: 2)) W").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                wattsColumn("CPU", power?.cpuWatts)
                if let system = power?.systemWatts {
                    Divider()
                    wattsColumn(lang.text(.system), system)
                }
                Divider()
                wattsColumn(lang.text(.battery), power?.batteryWatts)
            }.fixedSize(horizontal: false, vertical: true)
            if let power, power.batteryState != nil || power.batteryPercent != nil {
                HStack(spacing: 5) {
                    Image(systemName: "battery.75")
                    Text(batteryLabel(power.batteryState))
                    if let percent = power.batteryPercent { Text(display(percent, digits: 0) + "%") }
                }.font(.caption).foregroundStyle(.secondary)
            }
        }.panelCard()
    }

    private func wattsColumn(_ label: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(display(value, digits: 2) + " W").font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func batteryLabel(_ state: BatteryState?) -> String {
        switch state {
        case .charging: lang.text(.charging)
        case .discharging: lang.text(.discharging)
        case .onExternalPower: lang.text(.external)
        case .full: lang.text(.full)
        case nil: lang.text(.level)
        }
    }
}

private extension View {
    func panelCard() -> some View {
        padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary))
    }
}

private struct CPUHistory: View {
    let history: RingBuffer<Double?>

    var body: some View {
        Canvas { context, size in
            let bottom = size.height - 1
            for fraction in [0.0, 0.5, 1.0] {
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: bottom * fraction))
                grid.addLine(to: CGPoint(x: size.width, y: bottom * fraction))
                context.stroke(grid, with: .color(.secondary.opacity(0.16)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
            }
            let step = size.width / 59
            var points = [CGPoint]()
            func drawSegment() {
                guard let first = points.first, let last = points.last else { return }
                var line = Path()
                line.addLines(points)
                var area = line
                area.addLine(to: CGPoint(x: last.x, y: bottom))
                area.addLine(to: CGPoint(x: first.x, y: bottom))
                area.closeSubpath()
                context.fill(area, with: .color(.blue.opacity(0.12)))
                context.stroke(line, with: .color(.blue), lineWidth: 1.6)
                if points.count == 1 {
                    context.fill(Path(ellipseIn: CGRect(x: first.x - 1.5, y: first.y - 1.5, width: 3, height: 3)),
                                 with: .color(.blue))
                }
                points.removeAll(keepingCapacity: true)
            }
            for (index, percent) in history.enumerated() {
                if let percent {
                    points.append(CGPoint(x: step * Double(60 - history.count + index), y: bottom * (1 - percent / 100)))
                } else { drawSegment() }
            }
            drawSegment()
        }
    }
}

private struct SettingsPanel: View {
    @ObservedObject var model: MonitorModel
    @ObservedObject var login: LoginItemModel

    private var lang: AppLanguage { model.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(lang.text(.settings)).font(.headline)
            field(.language) {
                Picker(lang.text(.language), selection: $model.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(lang.name(of: language)).tag(language)
                    }
                }.labelsHidden()
            }
            field(.menuStyle) {
                Picker(lang.text(.menuStyle), selection: $model.style) {
                    ForEach(MenuBarStyle.allCases, id: \.self) { Text(lang.text($0.labelKey)).tag($0) }
                }.labelsHidden()
            }
            field(.refresh) {
                Picker(lang.text(.refresh), selection: $model.interval) {
                    ForEach(PanelInterval.allCases, id: \.self) { Text(lang.text(.seconds, String($0.rawValue))).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            Divider()
            Toggle(lang.text(.login), isOn: Binding(get: { login.registered }, set: { login.setEnabled($0) }))
                .toggleStyle(.switch).disabled(!login.isAppBundle)
            if !login.isAppBundle {
                Text(lang.text(.bundleHint)).font(.caption).foregroundStyle(.secondary)
            } else if login.status == .requiresApproval {
                Button(lang.text(.approval)) { login.openSettings() }.buttonStyle(.link)
            } else if login.status == .notFound {
                Text(lang.text(.notFound)).font(.caption).foregroundStyle(.secondary)
            }
            if let code = login.errorCode {
                Text(lang.text(.loginError, String(code))).font(.caption).foregroundStyle(.secondary)
            }
        }
        .panelCard()
        .onAppear { login.refresh() }
    }

    private func field(_ key: L10n, @ViewBuilder control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lang.text(key)).font(.caption).foregroundStyle(.secondary)
            control().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
