import Foundation
import Testing

@testable import AAMCore

/// In which order the lines stand when a person clicks a column.
struct ProcessOrderTests {
  typealias Scene = VerdictScene
  typealias Column = ProcessOrder.Column

  /// Five processes that differ in everything a column can show, and two that are like the first.
  static let profiles: [ProcessProfile] = {
    let hour = 3600.0
    func profile(
      _ pid: Int32, _ name: String, _ kind: Verdict.Kind, cpu: Double, megabytes: UInt64,
      disk: Double, idle: IdleTime, ports: [UInt16], of belonging: Belonging
    ) -> ProcessProfile {
      let process = ProcessRecord.make(
        pid, path: "/opt/bin/\(name)", cpu: .seconds(1), footprint: megabytes << 20, disk: .zero)
      return ProcessProfile(
        process, verdict: Verdict(kind, ""), belonging: belonging,
        usage: ProcessUsage(ownPercent: cpu, writtenPerSecond: disk), idle: idle, ports: ports)
    }
    let long = IdleTime.idle(since: Scene.ago(hours: 9), exactly: false)
    return [
      profile(
        10, "beta", .yourCall, cpu: 3, megabytes: 20, disk: 0, idle: long, ports: [],
        of: .application("Zeta")),
      profile(
        11, "alpha", .leaveIt, cpu: 90, megabytes: 10, disk: 2e6, idle: .busy(since: nil),
        ports: [8080], of: .macOS),
      profile(
        12, "item 10", .canGo, cpu: 0, megabytes: 900, disk: 4e6,
        idle: .idle(since: Scene.ago(hours: 1), exactly: true), ports: [443, 9000],
        of: .project(Project(root: "/work/alpha"))),
      profile(
        13, "item 9", .comesBack, cpu: 40, megabytes: 30, disk: 9e6, idle: .notWatched,
        ports: [5432], of: .unknown),
      profile(
        14, "gamma", .inUse, cpu: 1012, megabytes: 40, disk: 1e6,
        idle: .idle(since: Scene.ago(hours: 3), exactly: true), ports: [3000],
        of: .engine(.openCode)),
      // These read like the first one.
      profile(
        9, "beta", .yourCall, cpu: 3.2, megabytes: 20, disk: 20_000, idle: long, ports: [],
        of: .application("Zeta")),
      profile(
        15, "beta", .yourCall, cpu: 2.9, megabytes: 20, disk: 0, idle: long, ports: [],
        of: .application("Zeta")),
    ]
  }()

  static func pids(_ order: ProcessOrder) -> [Int32] {
    var question = ProcessQuestion()
    question.layout = .list
    question.order = order
    return ProcessListing(
      of: profiles, in: ProcessTree(profiles.map(\.process)), offering: [], for: question,
      ownUser: 501, now: Scene.now
    ).pids
  }

  static let columns: [(Column, first: [Int32], turned: [Int32])] = [
    // As people count, so 9 comes before 10.
    (.name, [11, 9, 10, 15, 14, 13, 12], [12, 13, 14, 9, 10, 15, 11]),
    (.verdict, [12, 9, 10, 15, 14, 13, 11], [11, 13, 14, 9, 10, 15, 12]),
    (.cpu, [14, 11, 13, 9, 10, 15, 12], [12, 9, 10, 15, 13, 11, 14]),
    (.memory, [12, 14, 13, 9, 10, 15, 11], [11, 9, 10, 15, 13, 14, 12]),
    (.disk, [13, 12, 11, 14, 9, 10, 15], [9, 10, 15, 14, 11, 12, 13]),
    // What nobody watches is not the most idle, and not the least either.
    (.idle, [9, 10, 15, 14, 12, 11, 13], [11, 12, 14, 9, 10, 15, 13]),
    // Whoever has no port is not looked for by it.
    (.ports, [12, 14, 13, 11, 9, 10, 15], [11, 13, 14, 12, 9, 10, 15]),
    (.belongsTo, [12, 11, 13, 14, 9, 10, 15], [9, 10, 15, 14, 13, 11, 12]),
    (.pid, [9, 10, 11, 12, 13, 14, 15], [15, 14, 13, 12, 11, 10, 9]),
  ]

  @Test(arguments: columns)
  func `a click sorts by a column, another one turns it around, and what is alike stays`(
    column: Column, first: [Int32], turned: [Int32]
  ) {
    var order = ProcessOrder(by: column)
    #expect(Self.pids(order) == first)

    order.order = order.order == .forward ? .reverse : .forward
    #expect(Self.pids(order) == turned)
  }

  @Test func `every column can be sorted by`() {
    #expect(Set(Self.columns.map(\.0)) == Set(Column.allCases))
  }

  /// Processes that do nothing would trade places with every look if their noise counted.
  @Test func `a difference nobody can see does not move a line`() {
    func pids(cpu: [Double], bytes: [UInt64]) -> [[Int32]] {
      let profiles = zip(cpu, bytes).enumerated().map { place, amounts in
        ProcessProfile(
          .make(Int32(20 + place), cpu: .seconds(1), footprint: amounts.1),
          usage: ProcessUsage(ownPercent: amounts.0))
      }
      return [Column.cpu, .memory].map { column in
        var question = ProcessQuestion()
        question.order = ProcessOrder(by: column)
        return ProcessListing(
          of: profiles, in: ProcessTree(profiles.map(\.process)), offering: [], for: question,
          ownUser: 501, now: Scene.now
        ).pids
      }
    }

    #expect(
      pids(cpu: [0.1, 0.4, 0.2], bytes: [39_000_000, 39_020_000, 39_040_000])
        == pids(cpu: [0.3, 0, 0.1], bytes: [39_040_000, 39_000_000, 39_010_000]))
  }
}
