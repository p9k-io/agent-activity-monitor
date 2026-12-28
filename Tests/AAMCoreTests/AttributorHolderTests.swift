import AAMCore
import Foundation
import Testing

/// The system starts a virtual machine for the tool that asked for it, so the machine itself tells
/// nothing about whose it is.
struct AttributorHolderTests {
  typealias Scene = VerdictScene

  static let machine = BelongingTests.machine

  /// The process that keeps the machine running. It lives on without the command that started it.
  static func hostagent(markers: [String: String] = [:]) -> ProcessRecord {
    .make(
      210, path: "/opt/homebrew/bin/limactl", arguments: ["limactl", "hostagent"],
      cwd: Scene.storefront, markers: markers)
  }

  func attributed(_ pid: Int32, in scene: Scene) -> AttributedProcess? {
    scene.reading.inventory.projects
      .flatMap { $0.sessions.flatMap(\.processes) + $0.loose }
      .first { $0.process.pid == pid }
  }

  @Test func `a machine belongs to the Session whose tool holds it`() {
    let scene = Scene.session(.working, Self.machine, Self.hostagent(markers: ["ID": "a"]))
      .with { $0.parents = [200: 210] }

    #expect(scene.reading.inventory.session(owning: 200)?.session.id.value == "a")
    #expect(attributed(200, in: scene)?.evidence == .tagged)
    #expect(attributed(200, in: scene)?.kind == .virtualMachine)
  }

  @Test func `it goes on belonging to it for the reason its holder does`() {
    let holder = Self.hostagent(markers: ["ID": "a"])
    let scene = Scene.session(.working, Self.machine, holder).with {
      $0.parents = [200: 210]
      let seen = Memory.Lineage(
        session: SessionID(harness: .claudeCode, value: "a"),
        project: Project(root: Scene.storefront))
      $0.memory.lineage = [holder.key: seen, Self.machine.key: seen]
    }

    #expect(scene.reading.inventory.session(owning: 200)?.session.id.value == "a")
    #expect(attributed(210, in: scene)?.evidence == .tagged)
    #expect(attributed(200, in: scene)?.evidence == .tagged)
  }

  @Test func `a machine whose holder nobody can place stays without a place as well`() {
    let scene = Scene.session(
      .working, Self.machine, .make(210, path: "/opt/homebrew/bin/limactl")
    ).with { $0.parents = [200: 210] }

    #expect(scene.reading.inventory.unattributed.map(\.pid).sorted() == [80, 90, 200, 210])
  }

  @Test func `it was left behind together with its holder, and both go together`() throws {
    let scene = Scene.leftBehind(Self.machine, Self.hostagent(markers: Scene.markerOfGone))
      .with { $0.parents = [200: 210] }

    #expect(attributed(200, in: scene)?.isOrphan == true)
    #expect(attributed(200, in: scene)?.formerSession == Scene.gone)
    let finding = try #require(scene.findings.first)
    #expect(scene.findings.count == 1)
    #expect(Set(finding.processes.map(\.pid)) == [200, 210])
  }

  @Test func `without its holder it is remembered like any other process`() {
    let scene = Scene.leftBehind(Self.machine).with {
      $0.parents = [200: 210]
      $0.memory.lineage = [
        Self.machine.key: Memory.Lineage(
          session: Scene.gone, project: Project(root: Scene.storefront))
      ]
    }

    #expect(attributed(200, in: scene)?.formerSession == Scene.gone)
    #expect(scene.findings.map { $0.processes.map(\.pid) } == [[200]])
  }
}
