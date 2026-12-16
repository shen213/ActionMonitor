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

    @Environment(\.colorScheme) private var scheme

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
        let load = MetricLoad.evaluate(.cpu, model.frame?.cpu?.totalPercent)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(lang.text(.cpuUsage)).font(.headline)
                Spacer()
                Text(display(model.frame?.cpu?.totalPercent) + "%").font(.system(size: 26, weight: .medium))
                    .foregroundStyle(load.color(in: scheme))
            }
            CPUHistory(history: model.history, intensity: load.intensity)
                .foregroundStyle(load.color(in: scheme, normal: .blue))
                .accessibilityLabel(lang.text(.history)).frame(height: 43)
            if model.topology.groups != nil {
                HStack(spacing: 14) {
                    groupBar(model.topology.levels.first { $0.name != "Efficiency" }?.name ?? "P",
                             model.frame?.cpu?.performancePercent, .blue)
                    groupBar("Efficiency", model.frame?.cpu?.efficiencyPercent, .teal)
                }
            }
        }.panelCard(load)
    }

    private func groupBar(_ name: String, _ percent: Double?, _ base: Color) -> some View {
        let load = MetricLoad.evaluate(.cpu, percent)
        let color = load.color(in: scheme, normal: base)
        return VStack(spacing: 3) {
            HStack {
                Text(lang.coreName(name))
                Spacer()
                Text(display(percent, digits: 0) + "%").foregroundStyle(load.color(in: scheme, normal: .secondary))
            }.font(.caption2).foregroundStyle(.secondary)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(color).frame(width: proxy.size.width * (percent ?? 0) / 100)
                }
            }.frame(height: 3)
        }.animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: load)
    }

    private var memoryCard: some View {
        let memory = model.frame?.memory
        let percent = memory?.usagePercent ?? 0
        let load = MetricLoad.memory(memory?.usagePercent, pressureLevel: memory?.pressureLevel)
        let color = load.color(in: scheme, normal: .teal)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(lang.text(.memory)).font(.headline)
                Spacer()
                Text(display(memory?.usagePercent) + "%").foregroundStyle(load.color(in: scheme))
            }
            Text("\(memoryGB(memory?.usedBytes)) / \(memoryGB(memory?.totalBytes)) GB")
                .font(.system(size: 22, weight: .medium)).foregroundStyle(load.color(in: scheme))
            ProgressView(value: percent, total: 100).tint(color)
                .accessibilityLabel(lang.text(.memoryPercent))
            Text(lang.text(.available, memoryGB(memory?.availableBytes))).font(.caption).foregroundStyle(.secondary)
        }.panelCard(load)
        .help(memory.map {
            "\(lang.text(.appMemory)) \(memoryGB($0.appBytes)) GB · \(lang.text(.wired)) \(memoryGB($0.wiredBytes)) GB · \(lang.text(.compressed)) \(memoryGB($0.compressedBytes)) GB"
        } ?? lang.text(.unavailable))
    }

    private var temperatureCard: some View {
        let reading = model.frame?.temperature
        let load = MetricLoad.temperature(reading?.celsius, thermal: thermal)
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(load.color(in: scheme, normal: reading == nil ? .secondary : .green)).frame(width: 7, height: 7)
                    Text(lang.text(.cpuTemp)).font(.headline)
                }
                if reading == nil {
                    Text(lang.text(.unavailable)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(display(reading?.celsius) + " °C").font(.system(size: 23, weight: .medium)).foregroundStyle(load.color(in: scheme))
        }.panelCard(load)
    }

    private var powerCard: some View {
        let power = model.frame?.power
        let cpu = MetricLoad.evaluate(.cpuPower, power?.cpuWatts)
        let gpuLoad = MetricLoad.evaluate(.gpuPower, power?.gpuWatts)
        let systemLoad = MetricLoad.evaluate(.systemPower, power?.systemWatts)
        let battery = MetricLoad.battery(power?.batteryPercent, state: power?.batteryState)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(lang.text(.power)).font(.headline)
                Spacer()
                if let gpu = power?.gpuWatts {
                    Text("GPU \(display(gpu, digits: 2)) W").font(.caption)
                        .foregroundStyle(gpuLoad.color(in: scheme, normal: .secondary))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: gpuLoad)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                wattsColumn("CPU", power?.cpuWatts, cpu)
                if let system = power?.systemWatts {
                    Divider()
                    wattsColumn(lang.text(.system), system, systemLoad)
                }
                Divider()
                wattsColumn(lang.text(.battery), power?.batteryWatts, battery)
            }.fixedSize(horizontal: false, vertical: true)
            if let power, power.batteryState != nil || power.batteryPercent != nil {
                HStack(spacing: 5) {
                    Image(systemName: "battery.75")
                    Text(batteryLabel(power.batteryState))
                    if let percent = power.batteryPercent { Text(display(percent, digits: 0) + "%") }
                }.font(.caption).foregroundStyle(battery.color(in: scheme, normal: .secondary))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: battery)
            }
        }.panelCard(max(cpu, gpuLoad, systemLoad))
    }

    private func wattsColumn(_ label: String, _ value: Double?, _ load: MetricLoad) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(display(value, digits: 2) + " W").font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(load.color(in: scheme))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: load)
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

private extension MetricLoad {
    func color(in scheme: ColorScheme, normal: Color = .primary) -> Color {
        let hue: Double
        switch severity {
        case .normal: return normal
        case .moderate: hue = 0.115
        case .high: hue = 0.065
        case .critical: hue = 0.002
        }
        // Dark surfaces need lighter foregrounds as the card tint grows stronger.
        let dark = scheme == .dark
        return Color(hue: hue, saturation: (dark ? 0.53 : 0.85) + 0.14 * intensity,
                     brightness: dark ? 0.98 : 0.58 - 0.10 * intensity)
    }
}

private struct PanelCard: ViewModifier {
    let load: MetricLoad
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        let ink = load.color(in: scheme)
        let strength = load.severity == .normal ? 0 : load.intensity
        content.padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: shape)
            .background(ink.opacity(strength * 0.40), in: shape)
            .overlay(shape.strokeBorder(.quaternary))
            .overlay(shape.strokeBorder(ink.opacity(strength * 0.80)))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: load)
    }
}

private extension View {
    func panelCard(_ load: MetricLoad = .normal) -> some View { modifier(PanelCard(load: load)) }
}

private struct CPUHistory: View {
    let history: RingBuffer<Double?>
    let intensity: Double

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
                var fillContext = context
                fillContext.opacity = 0.10 + intensity * 0.20
                fillContext.fill(area, with: .foreground)
                context.stroke(line, with: .foreground, lineWidth: 1.6)
                if points.count == 1 {
                    context.fill(Path(ellipseIn: CGRect(x: first.x - 1.5, y: first.y - 1.5, width: 3, height: 3)),
                                 with: .foreground)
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
