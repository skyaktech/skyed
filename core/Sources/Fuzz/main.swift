import Coverage
import Foundation

// Usage: Fuzz TARGET FILE [SECONDS]. Runs random inputs, and writes the one that it is trying to
// FILE. If that one crashes or hangs, `Fuzz TARGET FILE` runs it again. `make fuzz` starts this.
//
// An input that reaches new code is kept, and the next ones are made by changing those. That is how
// it gets past checks that random bytes never pass. Apple's compiler comes without libFuzzer, which
// does the same.

guard CommandLine.arguments.count >= 3, let target = targets[CommandLine.arguments[1]] else {
  FileHandle.standardError.write(
    Data("Usage: Fuzz \(targets.keys.sorted().joined(separator: "|")) FILE [SECONDS]\n".utf8))
  exit(2)
}
let name = CommandLine.arguments[1]
let input = CommandLine.arguments[2]
setvbuf(stdout, nil, _IOLBF, 0)

/// Runs in a task, as searches do in Skyed. Its stack is much smaller than the main thread's.
@MainActor func run(_ bytes: [UInt8]) {
  let done = DispatchSemaphore(value: 0)
  let task = Task.detached {
    target.run(bytes)
    done.signal()
  }
  if done.wait(timeout: .now() + 0.1) == .success { return }
  task.cancel()  // Searches may be slow, but then they have to stop.
  if done.wait(timeout: .now() + target.patience) == .timedOut {
    fatalError("hang: the input still runs after \(target.patience) seconds")
  }
}

guard CommandLine.arguments.count > 3, let seconds = Double(CommandLine.arguments[3]) else {
  run([UInt8](try Data(contentsOf: URL(filePath: input))))
  print("\(name): no crash with this input")
  exit(0)
}

// Whatever was written is still in the file after a crash.
let largest = 1 << 18
let file = open(input, O_WRONLY | O_CREAT | O_TRUNC, 0o644)

/// True if it reached new code.
@MainActor func tryInput(_ bytes: [UInt8]) -> Bool {
  if pwrite(file, bytes, bytes.count, 0) != bytes.count { fatalError("Can't write to \(input)") }
  ftruncate(file, off_t(bytes.count))
  _ = coverage_take_new()  // The fuzzer's own code doesn't count.
  run(bytes)
  return coverage_take_new() > 0
}

var random = SystemRandomNumberGenerator()
var kept = target.seeds + [[]]
var tried = 0
for seed in kept { _ = tryInput(seed) }
let start = Date()
var nextReport = 60.0
while true {
  let elapsed = -start.timeIntervalSinceNow
  if elapsed >= nextReport || elapsed >= seconds {
    print("\(name): \(tried) inputs, \(kept.count) kept, \(Int(elapsed)) s")
    nextReport += 60
  }
  if elapsed >= seconds { break }
  // The smaller of two, because large inputs take long.
  let pair = (0..<2).map { _ in kept.randomElement(using: &random)! }
  let bytes = changed(pair.min { $0.count < $1.count }!)
  if tryInput(bytes) { kept.append(bytes) }
  tried += 1
}
unlink(input)
try FileManager.default.removeItem(at: folder)

@MainActor func changed(_ original: [UInt8]) -> [UInt8] {
  var bytes = original
  for _ in 0..<(1 << Int.random(in: 0...3, using: &random)) {
    let at = Int.random(in: 0...bytes.count, using: &random)
    let end = min(bytes.count, at + (1 << Int.random(in: 0...8, using: &random)))
    switch Int.random(in: 0..<100, using: &random) {
    case 0..<20 where at < bytes.count:
      bytes[at] ^= 1 << UInt8.random(in: 0..<8, using: &random)
    case 20..<40 where at < bytes.count: bytes[at] = .random(in: 0...255, using: &random)
    case 40..<50: bytes.insert(.random(in: 0...255, using: &random), at: at)
    case 50..<65: bytes.removeSubrange(at..<end)
    case 65..<85: bytes.insert(contentsOf: target.pieces.randomElement(using: &random)!, at: at)
    case 85..<93:
      let other = kept.randomElement(using: &random)!
      let from = Int.random(in: 0...other.count, using: &random)
      bytes.replaceSubrange(at..., with: other[from...])
    default:
      // Mostly a few times. Rarely enough for the code that only runs in large files.
      let most = Int.random(in: 0..<50, using: &random) == 0 ? 16 : 4
      let count = 1 << Int.random(in: 0...most, using: &random)
      let part = bytes[at..<end]
      if part.count * count + bytes.count <= largest {
        bytes.insert(contentsOf: repeatElement(part, count: count).joined(), at: at)
      }
    }
  }
  return Array(bytes.prefix(largest))
}
