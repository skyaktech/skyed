import XCTest

@testable import BenchCore

final class ReportTests: XCTestCase {
  private func report(
    window: [Double] = [100], text: [Double]? = nil, memory: [Double] = [200], cpu: [Double] = [1]
  ) -> Report {
    Report(
      app: "Test", version: "1", file: nil,
      windowMs: window, firstTextMs: text, memoryMB: memory, idleCPUPercent: cpu)
  }

  func testMedian() {
    XCTAssertEqual(median([3, 1, 2]), 2)
    XCTAssertEqual(median([4, 1, 2, 3]), 2.5)
  }

  func testRunsWithinTenPercentAgree() throws {
    let rows = try compare(report(), report(window: [110], memory: [182]))
    XCTAssertEqual(rows.map(\.agrees), [true, true, true])
  }

  func testRunsMoreThanTenPercentApartDisagree() throws {
    XCTAssertFalse(try compare(report(), report(window: [111]))[0].agrees)
    XCTAssertFalse(try compare(report(window: [111]), report())[0].agrees)
    XCTAssertFalse(try compare(report(), report(memory: [250]))[1].agrees)
    XCTAssertFalse(try compare(report(), report(cpu: [2]))[2].agrees)
  }

  func testComparesMediansNotOutliers() throws {
    XCTAssertTrue(
      try compare(report(window: [99, 100, 900]), report(window: [100, 101, 102]))[0].agrees)
  }

  func testComparesFirstText() throws {
    let rows = try compare(report(text: [100]), report(text: [150]))
    XCTAssertEqual(rows.map(\.agrees), [true, false, true, true])
  }

  func testFirstTextInOnlyOneRunDisagrees() throws {
    XCTAssertFalse(try compare(report(text: [100]), report()).allSatisfy(\.agrees))
  }

  func testRefusesReportsThatCannotBeCompared() {
    var other = report()
    other.app = "Other"
    XCTAssertThrowsError(try compare(report(), other))
    other = report()
    other.file = "other.rs"
    XCTAssertThrowsError(try compare(report(), other))
    XCTAssertThrowsError(try compare(report(), report(window: [100, 100])))
  }

  func testReportSurvivesJSON() throws {
    let original = report(text: [5])
    let copy = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(original))
    XCTAssertEqual(copy, original)
  }
}
