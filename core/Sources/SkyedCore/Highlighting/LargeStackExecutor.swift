import Foundation

/// Runs an actor on a thread of its own with room for deep nesting.
///
/// The parser calls itself for every level. Swift's shared threads have so little stack that 60 KB
/// of nested code would crash Skyed.
final class LargeStackExecutor: SerialExecutor, @unchecked Sendable {
  /// Only address space: macOS adds memory once the stack is used. The deepest code found
  /// needs 16 to 32 MB for a text of 1 MB.
  private static let stackSize = 256 << 20

  /// Guards the two below.
  private let condition = NSCondition()
  private var jobs: [UnownedJob] = []
  private var isStopped = false

  init() {
    // The thread keeps this object alive until `stop`.
    let thread = Thread { self.run() }
    thread.stackSize = Self.stackSize
    thread.qualityOfService = .userInitiated
    thread.name = "Highlighter"
    thread.start()
  }

  /// Ends the thread after the jobs it already has.
  func stop() {
    condition.withLock {
      isStopped = true
      condition.signal()
    }
  }

  func enqueue(_ job: consuming ExecutorJob) {
    let job = UnownedJob(job)
    condition.withLock {
      jobs.append(job)
      condition.signal()
    }
  }

  private func run() {
    while let job = nextJob() {
      autoreleasepool { job.runSynchronously(on: asUnownedSerialExecutor()) }
    }
  }

  private func nextJob() -> UnownedJob? {
    condition.withLock {
      while jobs.isEmpty && !isStopped { condition.wait() }
      return jobs.isEmpty ? nil : jobs.removeFirst()
    }
  }
}
