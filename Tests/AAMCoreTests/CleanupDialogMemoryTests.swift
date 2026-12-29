import AAMCore
import Foundation
import Testing

/// The memory in use before and after a Cleanup, as the dialog shows it when it is over.
struct CleanupDialogMemoryTests {
  static let gigabyte: UInt64 = 1 << 30

  /// - Parameters:
  ///   - before: Gigabytes in use when the person said yes. Nil when macOS did not say.
  ///   - after: The same when it was over. Nil until it is measured.
  static func report(before: UInt64?, after: UInt64?) throws -> CleanupReport {
    var report = try CleanupReportTests.report(usedBefore: before.map { $0 * gigabyte })
    report.usedAfter = after.map { $0 * gigabyte }
    return report
  }

  /// The words that are there do not move when the rest comes.
  @Test func `the first figure is told at once, and the second one is added to it`() throws {
    let first = try Self.report(before: 48, after: nil).memoryLine
    let both = try Self.report(before: 48, after: 44).memoryLine

    #expect(first == "Memory in use on this Mac: 48 GB before")
    #expect(both == "Memory in use on this Mac: 48 GB before, 44 GB now")
  }

  @Test func `without the first figure there is nothing to compare`() throws {
    let report = try Self.report(before: nil, after: 44)

    #expect(report.memoryLine == nil)
    #expect(report.memoryBar(of: 128 * Self.gigabyte) == nil)
  }

  @Test func `the bar stands at the first figure until there is a second one`() throws {
    let waiting = try #require(
      try Self.report(before: 48, after: nil).memoryBar(of: 128 * Self.gigabyte))
    let done = try #require(
      try Self.report(before: 48, after: 32).memoryBar(of: 128 * Self.gigabyte))

    #expect(waiting.before == 0.375)
    #expect(waiting.now == 0.375)
    #expect(done.before == 0.375)
    #expect(done.now == 0.25)
  }

  /// Others go on working meanwhile.
  @Test func `more can be in use than before`() throws {
    let bar = try #require(
      try Self.report(before: 48, after: 64).memoryBar(of: 128 * Self.gigabyte))

    #expect(bar.before == 0.375)
    #expect(bar.now == 0.5)
  }

  @Test func `the bar never leaves its place`() throws {
    let bar = try #require(
      try Self.report(before: 130, after: 129).memoryBar(of: 128 * Self.gigabyte))

    #expect(bar.before == 1)
    #expect(bar.now == 1)
    #expect(try Self.report(before: 48, after: 44).memoryBar(of: 0) == nil)
  }
}
