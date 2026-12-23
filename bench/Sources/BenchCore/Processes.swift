import Darwin
import Foundation

struct Usage {
  var memoryBytes: UInt64
  var cpuNanoseconds: Double
}

enum Processes {
  /// Every process of the app: its own, their children, and helpers that macOS starts on its
  /// behalf (XPC services), which only the "responsible process" links back to it.
  static func group(of roots: Set<pid_t>) -> Set<pid_t> {
    let all = all()
    var group = roots
    var grew = true
    while grew {
      let found = all.filter {
        !group.contains($0)
          && (group.contains(responsible(for: $0)) || group.contains(parent(of: $0)))
      }
      group.formUnion(found)
      grew = !found.isEmpty
    }
    return group
  }

  /// Processes whose program is inside the app bundle.
  static func running(in app: URL) -> [pid_t] { all().filter { isRunning($0, in: app) } }

  static func isRunning(_ pid: pid_t, in app: URL) -> Bool {
    path(of: pid)?.hasPrefix(realPath(app.path) + "/") == true
  }

  static func isRunning(_ pid: pid_t) -> Bool { path(of: pid) != nil }

  static func path(of pid: pid_t) -> String? {
    var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
  }

  /// Fails rather than report too little if a live process can't be read.
  static func usage(of group: Set<pid_t>) throws -> [pid_t: Usage] {
    var usages: [pid_t: Usage] = [:]
    for pid in group {
      var info = rusage_info_v4()
      let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
          proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
        }
      }
      guard result == 0 else {
        if let path = path(of: pid) { throw BenchError("can't read the memory of \(path)") }
        continue  // It has just exited.
      }
      usages[pid] = Usage(
        memoryBytes: info.ri_phys_footprint,  // The "Memory" column in Activity Monitor.
        cpuNanoseconds: Double(info.ri_user_time + info.ri_system_time) * nanosecondsPerTick)
    }
    return usages
  }

  static func realPath(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  private static func all() -> [pid_t] {
    var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 100)
    let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    return pids.prefix(max(0, Int(count))).filter { $0 > 0 }
  }

  private static func parent(of pid: pid_t) -> pid_t {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return -1 }
    return pid_t(info.pbi_ppid)
  }

  /// Apple has no public call for this. Only this tool uses it, never Skyed itself.
  private static func responsible(for pid: pid_t) -> pid_t { responsiblePID(pid) }

  private static let responsiblePID: @convention(c) (pid_t) -> pid_t = {
    let name = "responsibility_get_pid_responsible_for_pid"
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else {
      fatalError("\(name) is missing, so helper processes can't be counted")
    }
    return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
  }()

  private static let nanosecondsPerTick: Double = {
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    return Double(timebase.numer) / Double(timebase.denom)
  }()
}
