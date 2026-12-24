import BenchCore
import Foundation

let usage = """
  usage: bench run <app> [--file <file>] [--first-text [--driver <library>] [--keys] [--then <file>]] [--runs 20] [--settle 5] [--idle 5] [--json <report>]
         bench compare <report> <report>
  """

func fail(_ message: String, code: Int32 = 1) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(code)
}

func run(_ arguments: ArraySlice<String>) throws {
  var arguments = arguments
  guard let app = arguments.popFirst() else { fail(usage, code: 2) }
  var options = Options(app: URL(filePath: app))
  var json: URL?
  while let name = arguments.popFirst() {
    if name == "--first-text" {
      options.firstText = true
      continue
    }
    if name == "--keys" {
      options.keys = true
      continue
    }
    guard let value = arguments.popFirst() else { fail(usage, code: 2) }
    switch (name, Double(value)) {
    case ("--file", _): options.file = URL(filePath: value)
    case ("--driver", _): options.driver = URL(filePath: value)
    case ("--then", _): options.then = URL(filePath: value)
    case ("--json", _): json = URL(filePath: value)
    case ("--runs", let number?) where number >= 1: options.runs = Int(number)
    case ("--settle", let number?) where number >= 0: options.settle = number
    case ("--idle", let number?) where number > 0: options.idle = number
    default: fail(usage, code: 2)
    }
  }
  let report = try measureApp(options) { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
  print(report.summary)
  if let json { try JSONEncoder().encode(report).write(to: json) }
}

func compareReports(_ paths: ArraySlice<String>) throws {
  guard paths.count == 2 else { fail(usage, code: 2) }
  let reports = try paths.map {
    try JSONDecoder().decode(Report.self, from: Data(contentsOf: URL(filePath: $0)))
  }
  let rows = try compare(reports[0], reports[1])
  for row in rows { print(row.summary) }
  if !rows.allSatisfy(\.agrees) { fail("The two runs differ by more than 10%.") }
}

let arguments = CommandLine.arguments.dropFirst()
do {
  switch arguments.first {
  case "run": try run(arguments.dropFirst())
  case "compare": try compareReports(arguments.dropFirst())
  default: fail(usage, code: 2)
  }
} catch { fail("bench: \(error)") }
