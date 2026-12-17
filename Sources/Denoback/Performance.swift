import AppKit
import SwiftUI

/// What a wallpaper costs: the difference between “playing” and “paused”.
struct CostResult: Codable, Identifiable, Hashable {
    /// A measured difference with its uncertainty (one standard error).
    struct Value: Codable, Hashable {
        var mean: Double
        var error: Double

        /// Median instead of average: if another app gets busy for a moment, that spoils one pair, not the result.
        init(differences: [Double]) {
            func median(_ v: [Double]) -> Double {
                let s = v.sorted(), half = s.count / 2
                return s.isEmpty ? 0 : s.count % 2 == 1 ? s[half] : (s[half - 1] + s[half]) / 2
            }
            let m = median(differences)
            mean = m
            // Standard error of the median, estimated from the median deviation.
            error = 1.253 * 1.4826 * median(differences.map { abs($0 - m) }) / sqrt(Double(max(differences.count, 1)))
        }

        /// Clearly above the background noise.
        var isClear: Bool { mean > 2 * error }
        /// Upper end of what is plausible, if the value is lost in the noise.
        var ceiling: Double { max(mean, 0) + 2 * error }
    }

    var id: String { key }
    /// Wallpapers and modes that were measured; a new measurement of the same replaces the old one.
    var key: String
    var name: String
    var mode: String
    var date: Date
    /// Percent of one CPU core.
    var cpu: Value
    /// Percent of the GPU.
    var gpu: Value
    /// Watts of the whole Mac; `nil` where it can't be read.
    var power: Value?
    /// Power draw while paused.
    var idlePower: Double?
    /// Energy of a full battery in watt-hours.
    var battery: Double?

    /// Minutes of battery life lost per full charge at the given extra power.
    private func minutesLost(_ watts: Double) -> Double? {
        guard let battery, let idlePower, idlePower > 0, watts > 0 else { return nil }
        return (battery / idlePower - battery / (idlePower + watts)) * 60
    }

    /// Some values drowned in what else the Mac was doing.
    var isRough: Bool { !cpu.isClear || !gpu.isClear || power?.isClear == false }

    // MARK: Text

    var cpuText: String { Self.percent(cpu) }
    var gpuText: String { Self.percent(gpu) }

    var powerText: String? {
        power.map { $0.isClear ? String(format: "%.1f W", $0.mean) : String(format: "< %.1f W", max(0.1, $0.ceiling)) }
    }

    var batteryText: String? {
        guard let power else { return nil }
        if power.isClear { return minutesLost(power.mean).map { "−\(Self.duration($0))" } }
        return minutesLost(power.ceiling).map { "< \(Self.duration($0))" }
    }

    private static func percent(_ v: Value) -> String {
        if v.isClear { return String(format: v.mean < 10 ? "%.1f %%" : "%.0f %%", v.mean) }
        return String(format: "< %.1f %%", max(0.1, v.ceiling))
    }

    private static func duration(_ minutes: Double) -> String {
        let m = max(1, Int(minutes.rounded()))
        return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }
}

/// Measures the cost of the current wallpaper by pausing and resuming it several times.
final class CostMeter: ObservableObject {
    enum State: Equatable { case idle, running(progress: Double), failed(String) }

    private let manager: WallpaperManager
    @Published private(set) var state: State = .idle
    @Published private(set) var results: [CostResult]
    private var task: Task<Void, Never>?

    private static let defaultsKey = "performanceResults"
    /// Pairs of one phase with and one without the wallpaper.
    private static let pairs = 9
    private static let settle = 1.0, measure = 1.8
    static let seconds = Int((Double(pairs * 2) * (settle + measure)).rounded())

    init(manager: WallpaperManager) {
        self.manager = manager
        results = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([CostResult].self, from: $0) } ?? []
    }

    var isRunning: Bool { if case .running = state { return true } else { return false } }

    /// Result for what is playing right now.
    var current: CostResult? { results.first { $0.key == manager.playingDescription?.key } }

    func start() {
        guard !isRunning else { return }
        guard let playing = manager.playingDescription, manager.isActuallyPlaying else {
            state = .failed("The wallpaper isn't playing right now. Resume it and leave part of the desktop visible.")
            return
        }
        state = .running(progress: 0)
        task = Task { @MainActor in
            // With the display off nothing is drawn, and App Nap would stretch the phases.
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Measuring the wallpaper")
            defer {
                manager.setMeasuringPause(false)
                ProcessInfo.processInfo.endActivity(activity)
            }
            do {
                let result = try await run(playing)
                results.removeAll { $0.key == result.key }
                results.insert(result, at: 0)
                results = Array(results.prefix(8))
                save()
                state = .idle
            } catch let error as Failure {
                state = .failed(error.text)
            } catch {
                state = .idle   // canceled
            }
        }
    }

    func cancel() { task?.cancel() }

    func remove(_ result: CostResult) {
        results.removeAll { $0.id == result.id }
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(results), forKey: Self.defaultsKey)
    }

    private struct Failure: Error { let text: String }
    private struct Phase { var cpu = 0.0, gpu = 0.0, power: Double? }

    @MainActor private func run(_ playing: (key: String, name: String, mode: String)) async throws -> CostResult {
        let sensor = PowerSensor()
        var on: [Phase] = [], off: [Phase] = []
        // On-off, off-on, on-off …: a slow drift (e.g. the Mac calming down) then cancels out.
        let order = (0..<Self.pairs).flatMap { $0 % 2 == 0 ? [true, false] : [false, true] }
        for (i, plays) in order.enumerated() {
            manager.setMeasuringPause(!plays)
            try await Task.sleep(for: .seconds(Self.settle))
            let phase = try await Self.phase(sensor)
            guard manager.playingDescription?.key == playing.key, !plays || manager.isActuallyPlaying else {
                throw Failure(text: "The wallpaper stopped or changed during the measurement. Please try again.")
            }
            if plays { on.append(phase) } else { off.append(phase) }
            state = .running(progress: Double(i + 1) / Double(order.count))
        }
        let pairs = Array(zip(on, off))
        let watts = pairs.compactMap { a, b in a.power.flatMap { p in b.power.map { p - $0 } } }
        let idle = off.compactMap(\.power)
        return CostResult(
            key: playing.key, name: playing.name, mode: playing.mode, date: Date(),
            cpu: .init(differences: pairs.map { $0.cpu - $1.cpu }),
            gpu: .init(differences: pairs.map { $0.gpu - $1.gpu }),
            power: watts.count == pairs.count ? .init(differences: watts) : nil,
            idlePower: idle.isEmpty ? nil : idle.reduce(0, +) / Double(idle.count),
            battery: SystemCounters.batteryCapacity())
    }

    /// One phase; off the main thread, so reading the counters doesn't disturb the app.
    private static func phase(_ sensor: PowerSensor?) async throws -> Phase {
        let start = await Task.detached { SystemCounters.sample() }.value
        var watts: [Double] = []
        let steps = 6
        for _ in 0..<steps {
            try await Task.sleep(for: .seconds(measure / Double(steps)))
            if let w = sensor?.read() { watts.append(w) }
        }
        let end = await Task.detached { SystemCounters.sample() }.value
        let time = max(end.time - start.time, 0.1)
        return Phase(cpu: (end.cpu - start.cpu) / time * 100, gpu: (end.gpu - start.gpu) / time * 100,
                     power: watts.isEmpty ? nil : watts.reduce(0, +) / Double(watts.count))
    }
}

// MARK: - Page

struct PerformancePage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var meter: CostMeter

    var body: some View {
        PageScaffold(title: "Performance", subtitle: "What your wallpaper costs in CPU, GPU and battery.") {
            Card(title: "Current Wallpaper", footer: footer) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let result = meter.current {
                        tiles(result)
                        if result.isRough && !meter.isRunning {
                            Text("“<” is an upper limit: the wallpaper costs so little, or the Mac was so busy, that the exact value can't be told apart.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if case .failed(let text) = meter.state {
                        Label(text, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            let others = meter.results.filter { $0.id != meter.current?.id }
            if !others.isEmpty {
                Card(title: "Measured Before") {
                    ForEach(others) { result in
                        if result.id != others.first?.id { Divider().opacity(0.6).padding(.vertical, 6) }
                        row(result)
                    }
                }
            }

            Card(title: "Save Energy") {
                SettingRow(symbol: "eye", color: .blue, title: "Only When Visible",
                           subtitle: "Pauses while windows cover the desktop completely.") {
                    Toggle("", isOn: Binding(get: { model.settings.playback == .whenVisible },
                                             set: { model.manager.setPlaybackPolicy($0 ? .whenVisible : .always) }))
                        .toggleStyle(.switch).labelsHidden()
                }
                RowDivider()
                SettingRow(symbol: "bolt.fill", color: .yellow, title: "Only on Power Adapter",
                           subtitle: "On battery, the wallpaper stays still.") {
                    Toggle("", isOn: model.binding(\.onlyOnPower) { model.manager.setOnlyOnPower($0) })
                        .toggleStyle(.switch).labelsHidden()
                }
                RowDivider()
                SettingRow(symbol: "memorychip", color: .gray, title: "Memory", subtitle: "Used by Denoback right now") {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(SystemCounters.memory()), countStyle: .memory))
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .disabled(meter.isRunning)
        }
    }

    private var footer: String {
        "Denoback pauses and resumes the wallpaper several times and compares. This includes the work macOS does to draw it. "
            + "CPU is the share of one core. For a good result, leave the Mac alone and part of the desktop visible."
    }

    private var header: some View {
        HStack(spacing: 14) {
            IconBadge(symbol: "gauge.with.dots.needle.50percent", color: .mint, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                let playing = model.manager.playingDescription
                Text(playing?.name ?? "No animated wallpaper active").font(.title3.weight(.semibold)).lineLimit(1)
                Text(subtitle).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 12)
            if case .running(let progress) = meter.state {
                // Moves only between phases; a running animation would falsify the result.
                ProgressView(value: progress).frame(width: 110)
                Button("Cancel") { meter.cancel() }.glassButton().controlSize(.large)
            } else {
                Button { meter.start() } label: {
                    Label(meter.current == nil ? "Measure" : "Measure Again", systemImage: "stopwatch")
                }
                .glassButton(prominent: meter.current == nil)
                .controlSize(.large)
                .disabled(model.manager.playingDescription == nil)
            }
        }
    }

    private var subtitle: String {
        if meter.isRunning { return "Measuring, takes about \(CostMeter.seconds) seconds…" }
        guard let playing = model.manager.playingDescription else { return "Still wallpapers use almost no energy." }
        if let result = meter.current {
            return "\(playing.mode) · measured \(result.date.formatted(.dateTime.locale(Locale(identifier: "en_US")).month().day().hour().minute()))"
        }
        return "\(playing.mode) · not measured yet"
    }

    private func tiles(_ result: CostResult) -> some View {
        HStack(spacing: 10) {
            tile("cpu", "CPU", result.cpuText, "of one core")
            tile("square.stack.3d.up", "GPU", result.gpuText, "of the GPU")
            if let power = result.powerText { tile("bolt", "Power", power, "extra") }
            if let battery = result.batteryText { tile("battery.75percent", "Battery", battery, "per full charge") }
        }
    }

    private func tile(_ symbol: String, _ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(note).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous))
    }

    private func row(_ result: CostResult) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(result.name).font(.body.weight(.medium)).lineLimit(1)
                Text(result.mode).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            column("CPU", result.cpuText)
            column("GPU", result.gpuText)
            if let power = result.powerText { column("Power", power) }
            if let battery = result.batteryText { column("Battery", battery) }
            IconButton(symbol: "xmark", help: "Remove Result") { meter.remove(result) }
        }
    }

    private func column(_ title: String, _ value: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(value).font(.callout.weight(.medium)).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(width: 82, alignment: .trailing)
    }
}

/// Line in the quick panel: the measured cost, or the way to measure it.
struct CostLine: View {
    @ObservedObject var model: AppModel
    @ObservedObject var meter: CostMeter
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: "gauge.with.dots.needle.50percent").foregroundStyle(.secondary)
                if meter.isRunning {
                    Text("Measuring…")
                } else if let r = meter.current {
                    Text(["CPU \(r.cpuText)", "GPU \(r.gpuText)", r.batteryText.map { "Battery \($0)" } ?? r.powerText]
                        .compactMap { $0 }.joined(separator: "  ·  "))
                } else {
                    Text("Measure CPU, GPU and battery use")
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
            }
            .font(.caption.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .help("Performance")
    }
}
