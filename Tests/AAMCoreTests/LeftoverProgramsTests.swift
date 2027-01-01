import AAMCore
import Foundation
import Testing

/// What one Session left behind is told apart by program, so that one that goes on working does
/// not stand in the way of all others.
struct LeftoverProgramsTests {
  typealias Scene = VerdictScene

  static func left(
    _ pid: Int32, parent: Int32 = 1, _ path: String, _ arguments: [String] = [],
    marker: String = "gone"
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: path, arguments: arguments, cwd: Scene.storefront, rss: 10,
      markers: ["ID": marker])
  }

  @Test func `each program that was left behind is one finding, with everything below it`() throws {
    let job = Self.left(300, "/opt/bin/node", ["node", "jobs/import.mjs"])
    let workerOfJob = Self.left(301, parent: 300, "/opt/bin/worker")
    let first = Self.left(310, "/opt/bin/files-mcp")
    let second = Self.left(320, "/opt/bin/files-mcp")
    let below = Self.left(321, parent: 320, "/opt/bin/node", ["node", "jobs/import.mjs"])

    let findings = Scene.leftBehind(job, workerOfJob, first, second, below).findings

    let byTitle = Dictionary(uniqueKeysWithValues: findings.map { ($0.title, $0) })
    #expect(findings.count == 2)
    #expect(findings.allSatisfy { $0.kind == .ownerlessLeftover })
    #expect(findings.allSatisfy { $0.project == Project(root: Scene.storefront) })
    let mcp = try #require(byTitle["files-mcp"])
    #expect(mcp.processes.map(\.pid) == [310, 320, 321])
    #expect(mcp.memoryBytes == 30)
    // What runs below another program is a part of that one.
    #expect(byTitle["import.mjs"]?.processes.map(\.pid) == [300, 301])
  }

  @Test func `what hangs below something that is no leftover is a program of its own`() {
    // The shell was started by hand in the folder of the Project.
    let shell = ProcessRecord.make(90, path: "/bin/zsh", terminal: true)
    let job = Self.left(300, parent: 90, "/opt/bin/node", ["node", "jobs/import.mjs"])

    let findings = Scene.leftBehind(shell, job).findings

    #expect(findings.map(\.title) == ["import.mjs"])
    #expect(findings.map { $0.processes.map(\.pid) } == [[300]])
  }

  @Test func `the same program of two Sessions is two findings`() {
    let one = Self.left(300, "/opt/bin/files-mcp")
    let other = Self.left(310, "/opt/bin/files-mcp", marker: "other")
    let scene = Scene.leftBehind(one, other).with {
      $0.remember("other", endedAt: Scene.ago(hours: 7))
    }

    let findings = scene.findings

    #expect(findings.count == 2)
    #expect(
      findings.first { $0.processes == [one.key] }?.reason
        == .orphan(formerSession: Scene.gone, since: Scene.ago(hours: 5, minutes: 2)))
    #expect(
      findings.first { $0.processes == [other.key] }?.reason
        == .orphan(
          formerSession: SessionID(harness: .claudeCode, value: "other"), since: Scene.ago(hours: 7)
        ))
  }

  @Test func `what has ended is no leftover, however long nobody collects it`() {
    // Its parent has nothing to do with the Session.
    let shell = ProcessRecord.make(90, path: "/bin/zsh", terminal: true)
    let zombie = ProcessRecord.make(300, parent: 90, path: "node", zombie: true)
    let scene = Scene.leftBehind(shell, zombie).with {
      $0.memory.lineage[zombie.key] = Memory.Lineage(
        session: Scene.gone, project: Project(root: Scene.storefront))
    }

    #expect(scene.reading.inventory.projects.flatMap(\.loose).map(\.isOrphan) == [true])
    #expect(scene.findings.isEmpty)
  }

  @Test func `a leftover is judged by when its Session ended, not by what else was left`() {
    // Nobody saw the Session of these two, so the younger one decides about both.
    func orphan(_ pid: Int32, _ path: String, startedAgo minutes: Double) -> ProcessRecord {
      .make(
        pid, path: path, cwd: Scene.storefront,
        startedAfter: Scene.ago(minutes: minutes).timeIntervalSince(epoch),
        markers: ["ID": "never seen"])
    }
    let old = orphan(300, "/opt/bin/files-mcp", startedAgo: 60)
    let young = orphan(310, "/opt/bin/worker", startedAgo: 1)

    #expect(Scene(processes: [old]).findings.map(\.title) == ["files-mcp"])
    #expect(Scene(processes: [old, young]).findings.isEmpty)
  }
}
