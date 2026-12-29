import AppKit

let header = "date,commit,disk_bytes,logical_bytes,idle_footprint_bytes,idle_rss_bytes,idle_cpu_seconds_per_minute,idle_wakeups_per_minute,interrupt_wakeups_per_minute,machine,macos"
let settleSeconds = 60.0
let windowSeconds = 180.0
nonisolated(unsafe) var interrupted: sig_atomic_t = 0

struct Failure: Error, CustomStringConvertible {
    let description: String
}

struct Usage {
    let time = ProcessInfo.processInfo.systemUptime
    let footprint: UInt64
    let rss: UInt64
    let cpuSeconds: Double
    let idleWakeups: UInt64
    let interruptWakeups: UInt64

    init(_ pid: pid_t) throws {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard status == 0 else { throw Failure(description: "cannot read usage of pid \(pid)") }
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        footprint = info.ri_phys_footprint
        rss = info.ri_resident_size
        // Apple silicon reports these in mach ticks, not nanoseconds.
        cpuSeconds = Double(info.ri_user_time + info.ri_system_time) * Double(timebase.numer) / Double(timebase.denom) / 1e9
        idleWakeups = info.ri_pkg_idle_wkups
        interruptWakeups = info.ri_interrupt_wkups
    }
}

func output(_ path: String, _ arguments: [String]) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw Failure(description: "\(path) exited with \(process.terminationStatus)") }
    return String(decoding: data, as: UTF8.self)
}

func sysctlString(_ name: String) -> String {
    var size = 0
    sysctlbyname(name, nil, &size, nil, 0)
    var bytes = [UInt8](repeating: 0, count: size)
    sysctlbyname(name, &bytes, &size, nil, 0)
    return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
}

func executablePath(_ pid: pid_t) -> String? {
    var buffer = [UInt8](repeating: 0, count: 4096)
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
}

func running(_ name: String) -> [pid_t] {
    var all = [pid_t](repeating: 0, count: 16384)
    let count = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size))
    return all.prefix(Int(max(count, 0))).filter { executablePath($0)?.hasSuffix("/Contents/MacOS/\(name)") ?? false }
}

func size(of bundle: URL) throws -> (disk: Int, logical: Int) {
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .fileAllocatedSizeKey]
    guard let files = FileManager.default.enumerator(at: bundle, includingPropertiesForKeys: Array(keys)) else {
        throw Failure(description: "cannot read \(bundle.path)")
    }
    var total = (disk: 0, logical: 0)
    for case let file as URL in files {
        let values = try file.resourceValues(forKeys: keys)
        guard values.isRegularFile == true else { continue }
        total.disk += values.fileAllocatedSize ?? 0
        total.logical += values.fileSize ?? 0
    }
    return total
}

func hasOpenWindow(_ pid: pid_t) -> Bool {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains {
        $0[kCGWindowOwnerPID as String] as? pid_t == pid
            && $0[kCGWindowLayer as String] as? Int != Int(CGWindowLevelForKey(.statusWindow))
    }
}

func wait(_ seconds: Double, watching pid: pid_t, name: String) throws {
    let end = ProcessInfo.processInfo.systemUptime + seconds
    while true {
        guard interrupted == 0 else { throw Failure(description: "interrupted") }
        guard executablePath(pid) != nil else { throw Failure(description: "the app exited early") }
        guard running(name) == [pid] else { throw Failure(description: "another \(name) process appeared") }
        guard !hasOpenWindow(pid) else { throw Failure(description: "the app opened a window") }
        let left = end - ProcessInfo.processInfo.systemUptime
        if left <= 0 { return }
        Thread.sleep(forTimeInterval: min(left, 2))
    }
}

func quit(_ pid: pid_t) throws {
    NSRunningApplication(processIdentifier: pid)?.terminate()
    for _ in 0..<150 {
        if executablePath(pid) == nil { return }
        Thread.sleep(forTimeInterval: 0.1)
    }
    throw Failure(description: "pid \(pid) did not quit; quit it by hand")
}

func measure(_ bundle: URL, commit: String) throws -> String {
    guard let name = Bundle(url: bundle)?.executableURL?.lastPathComponent else {
        throw Failure(description: "\(bundle.path) is not an app")
    }
    guard running(name).isEmpty else { throw Failure(description: "\(name) is already running; quit it first") }
    let size = try size(of: bundle)
    // LaunchServices applies LSEnvironment; running the binary directly would skip it.
    _ = try output("/usr/bin/open", ["-n", "-g", bundle.path])
    var started: pid_t?
    for _ in 0..<100 where started == nil {
        Thread.sleep(forTimeInterval: 0.1)
        started = running(name).first
    }
    guard let pid = started else { throw Failure(description: "\(name) did not start") }

    let result = Result {
        try wait(settleSeconds, watching: pid, name: name)
        let before = try Usage(pid)
        try wait(windowSeconds, watching: pid, name: name)
        let after = try Usage(pid)
        print(try output("/usr/bin/footprint", ["-p", String(pid)]))
        return (before, after)
    }
    try quit(pid)
    let (before, after) = try result.get()

    let minutes = (after.time - before.time) / 60
    let version = ProcessInfo.processInfo.operatingSystemVersion
    return [
        ISO8601DateFormatter().string(from: Date()), commit, String(size.disk), String(size.logical),
        String(before.footprint), String(before.rss),
        String(format: "%.5f", (after.cpuSeconds - before.cpuSeconds) / minutes),
        String(format: "%.2f", Double(after.idleWakeups - before.idleWakeups) / minutes),
        String(format: "%.2f", Double(after.interruptWakeups - before.interruptWakeups) / minutes),
        sysctlString("hw.model"), "\(version.majorVersion).\(version.minorVersion)",
    ].joined(separator: ",")
}

func append(_ row: String, to file: URL) throws {
    if !FileManager.default.fileExists(atPath: file.path) {
        try (header + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((row + "\n").utf8))
    try handle.close()
}

setvbuf(stdout, nil, _IOLBF, 0)
guard CommandLine.arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: bench App.app commit results.csv\n".utf8))
    exit(2)
}
signal(SIGINT) { _ in interrupted = 1 }
signal(SIGTERM) { _ in interrupted = 1 }
do {
    let row = try measure(URL(fileURLWithPath: CommandLine.arguments[1]), commit: CommandLine.arguments[2])
    try append(row, to: URL(fileURLWithPath: CommandLine.arguments[3]))
    print(header)
    print(row)
} catch {
    FileHandle.standardError.write(Data("bench: \(error)\n".utf8))
    exit(1)
}
