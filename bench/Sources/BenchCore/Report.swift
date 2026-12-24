import Foundation

/// One value per launch, in launch order.
public struct Report: Codable, Equatable {
  public var app: String
  public var version: String
  public var file: String?
  public var windowMs: [Double]
  /// Only for apps that report it, see bench/README.md.
  public var firstTextMs: [Double]?
  /// 1 MB is 1,048,576 bytes.
  public var memoryMB: [Double]
  /// 100% is one core, as in Activity Monitor.
  public var idleCPUPercent: [Double]
  /// Until the text of a second file shows, in the running app.
  public var anotherFileMs: [Double]?
  /// The median key press of each launch, until it shows.
  public var keyPressMs: [Double]?
  /// The 95th percentile of each launch: 5 of its 100 key presses took longer.
  public var slowKeyPressMs: [Double]?

  var metrics: [(name: String, values: [Double]?)] {
    [
      ("window (ms)", windowMs), ("first text (ms)", firstTextMs),
      ("memory (MB)", memoryMB), ("idle CPU (%)", idleCPUPercent),
      ("another file (ms)", anotherFileMs), ("key press (ms)", keyPressMs),
      ("slow key (ms)", slowKeyPressMs),
    ]
  }

  public var summary: String {
    let rows = metrics.compactMap { name, values in
      values.map { row([name, number(median($0)), number($0.min()!), number($0.max()!)]) }
    }
    let file = file.map { " with \($0)" } ?? ""
    return
      (["\(app) \(version)\(file), \(windowMs.count) launches", row(["", "median", "min", "max"])]
      + rows).joined(separator: "\n")
  }
}

public struct Comparison {
  public var name: String
  public var first: Double?
  public var second: Double?

  /// True if the larger median is at most 10% above the smaller one.
  public var agrees: Bool {
    guard let first, let second else { return false }
    return max(first, second) <= min(first, second) * 1.1 + 1e-9
  }

  public var summary: String {
    row([name, first.map(number) ?? "-", second.map(number) ?? "-", agrees ? "agrees" : "DIFFERS"])
  }
}

public func compare(_ first: Report, _ second: Report) throws -> [Comparison] {
  guard first.app == second.app, first.file == second.file,
    first.windowMs.count == second.windowMs.count
  else { throw BenchError("the reports differ in app, file or number of launches") }
  return zip(first.metrics, second.metrics).compactMap { a, b in
    guard a.values != nil || b.values != nil else { return nil }
    return Comparison(name: a.name, first: a.values.map(median), second: b.values.map(median))
  }
}

func median(_ values: [Double]) -> Double {
  let sorted = values.sorted()
  let middle = sorted.count / 2
  return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
}

private func number(_ value: Double) -> String {
  String(format: "%.2f", value)
}

private func row(_ cells: [String]) -> String {
  cells.enumerated().map { index, cell in
    let padding = String(repeating: " ", count: max(0, (index == 0 ? 17 : 10) - cell.count))
    return index == 0 ? cell + padding : padding + cell
  }.joined(separator: " ")
}
