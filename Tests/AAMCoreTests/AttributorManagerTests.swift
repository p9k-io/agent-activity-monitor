import AAMCore
import Foundation
import Testing

/// A process manager runs things for everybody who asks. Whoever happened to start it first says
/// nothing about them.
struct AttributorManagerTests {
  typealias Rules = VerdictRulesTests

  static let root = ProcessRecord.make(100, path: "/opt/bin/claude", terminal: true)
  static let storefront = "/work/storefront"
  /// A Session that runs, and one that has ended.
  let session = Session.make("s1", root: root, project: storefront, markers: ["ID": ["s1"]])
  let ended = SessionID(harness: .claudeCode, value: "gone")

  static let managers = [Rules.pm2, Rules.supervisord, Rules.forever]

  static func manager(_ like: ProcessRecord, marker: String? = nil, parent: Int32 = 1)
    -> ProcessRecord
  {
    .make(
      60, parent: parent, path: like.executablePath, arguments: like.arguments, cwd: storefront,
      markers: marker.map { ["ID": $0] } ?? [:])
  }

  static func server(
    _ pid: Int32 = 200, parent: Int32 = 60, cwd: String = "/work/invoices", marker: String? = nil
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/node", arguments: ["node", "server.js"], cwd: cwd,
      markers: marker.map { ["ID": $0] } ?? [:])
  }

  /// Whatever comes first in the list, the answer has to be the same.
  func inventories(_ processes: ProcessRecord...) -> [Inventory] {
    var memory = Memory.empty
    memory.sessions[ended] = Memory.PastSession(
      project: Project(root: Self.storefront), title: nil, markers: ["ID": ["gone"]],
      lastSeenAt: epoch, endedAt: epoch)
    let all = [Self.root] + processes
    return [all, all.reversed()].map {
      Attributor().inventory(
        of: Snapshot(takenAt: epoch, processes: $0), sessions: [session], memory: memory)
    }
  }

  func loose(_ inventory: Inventory) -> [Int32] {
    inventory.projects.flatMap(\.loose).map(\.process.pid)
  }

  // MARK: Whoever has started it

  @Test(arguments: managers)
  func `what a process manager runs was not left behind with it`(like: ProcessRecord) {
    for result in inventories(Self.manager(like, marker: "gone"), Self.server()) {
      #expect(loose(result) == [60])
      #expect(result.unattributed.map(\.pid) == [200])
    }
  }

  @Test func `nor was what it runs through a package manager and a shell`() {
    let results = inventories(
      Self.manager(Rules.pm2, marker: "gone"),
      .make(201, parent: 60, path: "/opt/bin/node", arguments: ["npm start"]),
      .make(202, parent: 201, path: "/bin/sh", arguments: ["sh", "-c", "node server.js"]),
      Self.server(203, parent: 202))

    for result in results {
      #expect(loose(result) == [60])
      #expect(Set(result.unattributed.map(\.pid)) == [201, 202, 203])
    }
  }

  @Test func `nor was what runs in one that a leftover has started without a marker`() {
    let shell = ProcessRecord.make(50, path: "/bin/sh", markers: ["ID": "gone"])

    for result in inventories(shell, Self.manager(Rules.pm2, parent: 50), Self.server()) {
      // The process manager itself belongs to whoever has started it, as everything else does.
      #expect(loose(result) == [50, 60])
      #expect(result.unattributed.map(\.pid) == [200])
    }
  }

  /// A package runner is called what it runs. macOS does not tell what its own programs were
  /// started with, so the manager may show no marker.
  @Test(arguments: [
    (runner: ("/opt/bin/uv", ["uv", "run", "supervisord"]), manager: Rules.supervisord),
    (runner: ("/opt/bin/node", ["npm exec forever server.js"]), manager: Rules.forever),
  ])
  func `a process manager is of whoever has started the package runner around it`(
    runner: (path: String, arguments: [String]), manager: ProcessRecord
  ) {
    let runner = ProcessRecord.make(
      50, path: runner.path, arguments: runner.arguments, cwd: Self.storefront,
      markers: ["ID": "gone"])

    for result in inventories(runner, Self.manager(manager, parent: 50), Self.server()) {
      #expect(loose(result) == [50, 60])
      #expect(result.unattributed.map(\.pid) == [200])
    }
  }

  @Test func `what it runs is not claimed for the Project it was started in either`() {
    for result in inventories(Self.manager(Rules.pm2), Self.server(cwd: Self.storefront + "/web")) {
      #expect(loose(result) == [60])
      #expect(result.unattributed.map(\.pid) == [200])
    }
  }

  /// macOS does not tell what its own programs were started with, so a shell shows no marker.
  @Test func `what a live Session has started in a leftover belongs to that Session`() throws {
    let leftover = ProcessRecord.make(50, path: "/opt/bin/worker", markers: ["ID": "gone"])
    let shell = ProcessRecord.make(201, parent: 200, path: "/bin/sh")
    let deeper = ProcessRecord.make(202, parent: 201, path: "/usr/bin/tail")

    for result in inventories(leftover, Self.server(parent: 50, marker: "s1"), shell, deeper) {
      let own = try #require(result.projects.flatMap(\.sessions).first).processes
      #expect(own.map(\.process.pid) == [100, 200, 201, 202])
      #expect(own.map(\.evidence) == [.tree, .tagged, .tagged, .tagged])
      #expect(loose(result) == [50])
    }
  }

  /// A person works in that, whoever has opened it.
  @Test func `an application that it has opened there does not`() throws {
    let application = ProcessRecord.make(
      201, parent: 200, path: "/Applications/Example.app/Contents/MacOS/Example")

    for result in inventories(Self.server(parent: 1, marker: "s1"), application) {
      let own = try #require(result.projects.flatMap(\.sessions).first).processes
      #expect(own.map(\.process.pid) == [100, 200])
      #expect(result.unattributed.map(\.pid) == [201])
    }
  }

  @Test func `what runs in a process manager of that Session does not`() throws {
    let results = inventories(Self.manager(Rules.pm2, marker: "s1"), Self.server())

    for result in results {
      let own = try #require(result.projects.flatMap(\.sessions).first).processes
      #expect(own.map(\.process.pid) == [100, 60])
      #expect(result.unattributed.map(\.pid) == [200])
    }
  }

  // MARK: Its own marker

  @Test func `the marker of what it runs tells for whom that is`() throws {
    let results = inventories(
      Self.manager(Rules.pm2, marker: "gone"), Self.server(marker: "s1"),
      Self.server(210, marker: "gone"))

    for result in results {
      let project = try #require(result.projects.first { !$0.sessions.isEmpty })
      let own = try #require(project.sessions.first).processes
      #expect(own.map(\.process.pid) == [100, 200])
      #expect(own.last?.evidence == .tagged)
      #expect(project.loose.map(\.process.pid) == [60, 210])
      #expect(project.loose.allSatisfy { $0.isOrphan && $0.formerSession == ended })
    }
  }

  @Test func `and it holds for all that has started in turn`() {
    let bundler = ProcessRecord.make(201, parent: 200, path: "/opt/bin/esbuild")

    for result in inventories(Self.manager(Rules.pm2), Self.server(marker: "gone"), bundler) {
      #expect(loose(result) == [60, 200, 201])
      #expect(result.unattributed.isEmpty)
    }
  }
}
