import Darwin
import Foundation
import IOKit

/// Reads the CPU, GPU and power counters of macOS. Needs no admin rights; everything stays on the Mac.
///
/// Scenes and videos are not drawn by Denoback itself but by the WindowServer (and a video decoder), so looking only
/// at Denoback's own process would show almost nothing. The counters therefore cover all of them.
enum SystemCounters {
    struct Sample {
        let time: Double
        /// CPU seconds used so far by Denoback, the WindowServer and the video decoder.
        let cpu: Double
        /// GPU seconds used so far by Denoback and the WindowServer.
        let gpu: Double
    }

    static func sample() -> Sample {
        let (cpu, pids) = cpuTime()
        return Sample(time: ProcessInfo.processInfo.systemUptime, cpu: cpu, gpu: gpuTime(of: pids))
    }

    private static let helpers: Set<String> = ["WindowServer", "VTDecoderXPCService"]

    /// `ps` may read the times of system processes, which a normal app can't.
    private static func cpuTime() -> (Double, Set<Int32>) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Axo", "pid=,time=,comm="]
        process.environment = ["LC_ALL": "C"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return (0, [getpid()]) }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()

        var seconds = 0.0
        var pids: Set<Int32> = [getpid()]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = Int32(parts[0]) else { continue }
            let name = parts[2].trimmingCharacters(in: .whitespaces).split(separator: "/").last.map(String.init) ?? ""
            guard pid == getpid() || helpers.contains(name) else { continue }
            pids.insert(pid)
            seconds += parse(parts[1])
        }
        return (seconds, pids)
    }

    /// "210:50.10", also "1-02:03:04.50"
    static func parse(_ time: Substring) -> Double {
        let days = time.split(separator: "-")
        let clock = days.last.map { $0.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) } } ?? 0
        return clock + (days.count == 2 ? (Double(days[0]) ?? 0) * 86400 : 0)
    }

    /// GPU time per process, as the graphics driver reports it in the I/O Registry.
    private static func gpuTime(of pids: Set<Int32>) -> Double {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == 0 else { return 0 }
        defer { IOObjectRelease(iterator) }
        var nanoseconds = 0.0
        while case let gpu = IOIteratorNext(iterator), gpu != 0 {
            defer { IOObjectRelease(gpu) }
            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(gpu, kIOServicePlane, &children) == 0 else { continue }
            defer { IOObjectRelease(children) }
            while case let client = IOIteratorNext(children), client != 0 {
                defer { IOObjectRelease(client) }
                guard let creator = property(client, "IOUserClientCreator") as? String,   // "pid 420, WindowServer"
                      let pid = Int32(creator.dropFirst(4).prefix { $0.isNumber }), pids.contains(pid),
                      let usage = property(client, "AppUsage") as? [[String: Any]] else { continue }
                for entry in usage { nanoseconds += (entry["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0 }
            }
        }
        return nanoseconds / 1e9
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    // MARK: - Battery

    /// Energy of a full battery in watt-hours; `nil` on Macs without one.
    static func batteryCapacity() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        // macOS 27 keeps the capacity in a sub-dictionary.
        let details = property(service, "BatteryData") as? [String: Any]
        let capacity = property(service, "AppleRawMaxCapacity") ?? details?["AppleRawMaxCapacity"]
        guard let charge = (capacity as? NSNumber)?.doubleValue,
              let voltage = (property(service, "Voltage") as? NSNumber)?.doubleValue, charge > 0, voltage > 0 else { return nil }
        return charge / 1000 * voltage / 1000
    }

    /// Memory used by Denoback itself, in bytes.
    static func memory() -> Double {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? Double(info.ri_phys_footprint) : 0
    }
}

/// Power draw of the whole Mac in watts, from the system management controller (key "PSTR").
/// Not documented by Apple; where it is missing, the measurement simply leaves out power and battery.
final class PowerSensor {
    private struct Version { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
    private struct Limits { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
    private struct KeyInfo { var size: UInt32 = 0, type: UInt32 = 0; var attributes: UInt8 = 0 }
    private struct Message {
        var key: UInt32 = 0
        var version = Version()
        var limits = Limits()
        var info = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0, status: UInt8 = 0, command: UInt8 = 0
        var data: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }

    private var connection: io_connect_t = 0
    private static let key = "PSTR".utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    private static let floatType = "flt ".utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == 0 else { return nil }
        guard let watts = read(), watts > 0 else { IOServiceClose(connection); connection = 0; return nil }
    }

    deinit { if connection != 0 { IOServiceClose(connection) } }

    func read() -> Double? {
        var ask = Message()
        ask.key = Self.key
        ask.command = 9   // describe key
        guard let info = call(ask)?.info, info.size == 4, info.type == Self.floatType else { return nil }
        ask.info.size = info.size
        ask.command = 5   // read value
        guard let answer = call(ask) else { return nil }
        let value = withUnsafeBytes(of: answer.bytes) { $0.loadUnaligned(as: Float.self) }
        return value.isFinite && value >= 0 && value < 1000 ? Double(value) : nil
    }

    private func call(_ message: Message) -> Message? {
        var input = message, output = Message()
        var size = MemoryLayout<Message>.stride
        guard size == 80 else { return nil }
        let result = IOConnectCallStructMethod(connection, 2, &input, size, &output, &size)
        return result == 0 && output.result == 0 ? output : nil
    }
}
