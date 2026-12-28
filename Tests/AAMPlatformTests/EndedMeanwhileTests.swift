import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// When a process ends, the system hands all the CPU time it ever used to its parent, all at once.
/// What it used before anybody measured is not what its parent does now.
struct EndedMeanwhileTests {
  /// Where a child is that worked for a minute long ago. From its end until its parent has
  /// collected it, nobody has that minute.
  enum Child { case running, ending, collected }

  static func list(_ child: Child, after seconds: TimeInterval) -> Snapshot {
    let start = epoch.addingTimeInterval(-3600)
    let shell = ProcessRecord(
      pid: 100, parentPID: 1, groupID: 100, userID: 501, startedAt: start,
      executablePath: "/bin/zsh", arguments: ["zsh"], workingDirectory: nil, cpuTime: .zero,
      residentBytes: 0, isZombie: false, hasTerminal: true, markers: [:],
      collectedCPUTime: child == .collected ? .seconds(60) : .zero)
    let worker = ProcessRecord.make(
      101, parent: 100, path: "/opt/bin/example", cpu: .seconds(60), startedAfter: -1800)
    return Snapshot(
      takenAt: epoch.addingTimeInterval(seconds),
      processes: child == .running ? [shell, worker] : [shell])
  }

  static let ends = [
    [Child.ending, .collected, .collected], [.running, .ending, .collected],
    [.running, .running, .ending], [.running, .running, .collected],
  ]

  static func monitor(_ child: [Child]) -> Monitor {
    let lists = zip(child, [0, 0.1, 10]).map(Self.list)
    return Monitor(
      observer: Observer(source: ScriptedSource(lists), adapters: []), store: nil, ownUser: 501)
  }

  @Test(arguments: ends)
  func `what a process used before it was measured is charged to nobody`(child: [Child]) {
    let sample = Self.monitor(child).sample(over: 0)

    #expect(sample.groups.map(\.cpuPercent) == [0])
    #expect(sample.takenAt == epoch.addingTimeInterval(10))
  }

  @Test(arguments: ends)
  func `nobody becomes a Culprit by it`(child: [Child]) {
    #expect(CulpritsReport(in: Self.monitor(child), over: 0).culprits.map(\.cpuPercent) == [])
  }
}
