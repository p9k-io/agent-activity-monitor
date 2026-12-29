import AAMCore
import Foundation
import Testing

/// Which findings the section Cleanup lists where, and what it says about each of them.
struct CleanupListTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let megabyte: UInt64 = 1 << 20

  /// What the section lists after one look.
  ///
  /// - Parameter given: What is Stale, instead of what the rules find.
  static func list(_ scene: Scene, of given: [StaleFinding]? = nil) -> CleanupList {
    let findings = given ?? scene.findings
    let profiler = scene.profiler(of: findings)
    return CleanupList(
      of: findings, canGo: profiler.canGo, profiles: profiler.profiles(), kept: scene.kept,
      tree: scene.reading.tree, now: Scene.now, calendar: MomentWordingTests.calendar(),
      locale: MomentWordingTests.british)
  }

  /// Something a Session has left behind that holds so much memory.
  static func left(_ pid: Int32, _ name: String, holding bytes: UInt64 = 0) -> ProcessRecord {
    .make(pid, path: "/opt/bin/\(name)", footprint: bytes, markers: Rules.ofGone)
  }

  static func keep(_ processes: ProcessRecord..., since: Date = Scene.now) -> [Kept] {
    processes.map { Kept(key: $0.key, name: "\($0.name) then", since: since) }
  }

  // MARK: Which part a finding is in

  static let evening = Scene.leftBehind(
    left(200, "importer"), left(210, "server"), left(220, "exporter"), left(230, "watcher"),
    Scene.browser
  ).with {
    $0.sockets = .connecting([(70, 210)])
    $0.kept = keep(left(220, "exporter"))
  }

  @Test func `what can go, what is up to the person and what they keep stand apart`() {
    let list = Self.list(Self.evening)

    #expect(list.canGo.map(\.finding.title) == ["importer", "watcher"])
    #expect(Set(list.canGo.map(\.id)) == Set(Self.evening.profiler.canGo.map(\.id)))
    #expect(list.yourCall.map(\.finding.title) == ["server"])
    #expect(list.kept.map(\.name) == ["exporter"])
  }

  @Test func `a finding of which only a part is kept is in neither of the first two`() {
    let worker = ProcessRecord.make(201, parent: 200, path: "/opt/bin/worker")
    let list = Self.list(
      Scene.leftBehind(Self.left(200, "importer"), worker).with { $0.kept = Self.keep(worker) })

    #expect(list.canGo.isEmpty)
    #expect(list.yourCall.isEmpty)
    #expect(list.kept.map(\.name) == ["importer"])
  }

  // MARK: The order

  @Test func `the largest come first, and what reads the same goes by its name`() {
    // Only the last one reads as another number.
    let list = Self.list(
      .leftBehind(
        Self.left(200, "one", holding: 700 * Self.megabyte),
        Self.left(210, "two", holding: 700 * Self.megabyte + 900),
        Self.left(220, "three", holding: 700 * Self.megabyte + 400),
        Self.left(230, "four", holding: 900 * Self.megabyte)))

    #expect(list.canGo.map(\.finding.title) == ["four", "one", "three", "two"])
    #expect(list.canGo.map(\.memory) == [900, 700, 700, 700].map { Format.memory($0 << 20) })
  }

  @Test func `a few bytes more or less move no row`() {
    func titles(_ more: UInt64) -> [String] {
      Self.list(
        .leftBehind(
          Self.left(200, "one", holding: 700 * Self.megabyte),
          Self.left(210, "two", holding: 700 * Self.megabyte + more))
      ).canGo.map(\.finding.title)
    }

    #expect(titles(0) == titles(900))
  }

  // MARK: What stands below the name

  /// A finding about one process that has done nothing for 9h 40m.
  static func finding(
    _ kind: StaleFinding.Kind, _ reason: StaleFinding.Reason, in root: String? = "/work/api",
    session: SessionID? = nil, of process: ProcessRecord = left(200, "example")
  ) -> StaleFinding {
    StaleFinding(
      kind: kind, reason: reason, title: process.name, project: root.map(Project.init(root:)),
      session: session, processes: [process.key], memoryBytes: 0)
  }

  static let details: [(StaleFinding, String)] = [
    (
      finding(
        .idleHelper,
        .helperIdle(
          since: Scene.ago(hours: 2, minutes: 5), startsAgain: "the next build starts it again"),
        in: nil), "Idle helper · no work for 2h 5m, the next build starts it again"
    ),
    (
      finding(
        .idleSession, .sessionIdle(since: Scene.ago(hours: 66)),
        session: SessionID(harness: .openCode, value: "a")),
      "Idle session · OpenCode in api, no activity for 2d 18h"
    ),
    (
      finding(.idleDevServer, .serverIdle(since: Scene.ago(hours: 9, minutes: 40))),
      "Idle dev server · api, no work for 9h 40m"
    ),
    (
      finding(
        .ownerlessLeftover,
        .orphan(formerSession: Scene.gone, since: Scene.ago(hours: 5, minutes: 2)),
        session: Scene.gone),
      "Ownerless leftover · api, its Session ended 5h 2m ago"
    ),
    (
      finding(.forgottenInducedLoad, .projectQuiet(since: Scene.ago(hours: 3))),
      "Forgotten induced load · api, nothing worked in the Project for 3h 0m"
    ),
  ]

  @Test(arguments: details)
  func `what can go says what it is, whose it is and why`(finding: StaleFinding, text: String) {
    let list = Self.list(.leftBehind(Self.left(200, "example")), of: [finding])

    #expect(list.canGo.map(\.detail) == [text])
  }

  @Test func `a server says on which ports it listens`() throws {
    func detail(_ ports: UInt16...) throws -> String {
      let scene = Scene.leftBehind(Rules.leftServer, .make(201, parent: 200, path: Rules.node))
        .with {
          $0.sockets = SocketTable(
            listeners: ports.map { Listener(pid: 201, port: $0, reach: .thisMac) })
        }
      return try #require(Self.list(scene).canGo.first).detail
    }

    #expect(try detail(3000) == "Idle dev server · storefront, no work for 3h 2m · port 3000")
    #expect(
      try detail(3000, 3001) == "Idle dev server · storefront, no work for 3h 2m · ports 3000, 3001"
    )
    #expect(try detail() == "Idle dev server · storefront, no work for 3h 2m")
  }

  /// It is a leftover long before anybody would call it idle.
  @Test func `a server that was left behind says its port as well`() {
    let processes = [
      Self.left(200, "importer"), Self.left(210, "redis-server"),
      .make(220, path: Rules.node, arguments: ["node", "vite"], markers: Rules.ofGone),
    ]
    let scene = Scene(processes: processes).with {
      $0.sockets = SocketTable(
        listeners: [(200, 51_234), (210, 6379), (220, 5173)].map {
          Listener(pid: $0.0, port: $0.1, reach: .thisMac)
        })
    }
    let findings = processes.map {
      Self.finding(
        .ownerlessLeftover, .orphan(formerSession: Scene.gone, since: Scene.ago(hours: 1)), of: $0)
    }
    let list = Self.list(scene, of: findings)

    let text = "Ownerless leftover · api, its Session ended 1h 0m ago"
    #expect(list.canGo.map(\.finding.title) == ["importer", "node", "redis-server"])
    #expect(list.canGo.map(\.detail) == [text, "\(text) · port 5173", "\(text) · port 6379"])
  }

  /// A build server waits on a port of its own choice, and nobody knows it by that.
  @Test func `the port of anything else is no help`() throws {
    let scene = Scene(processes: [Rules.gradle]).with {
      $0.sockets = SocketTable(
        listeners: [Listener(pid: 200, port: 51_234, reach: .thisMac)])
    }

    #expect(
      try #require(Self.list(scene).canGo.first).detail
        == "Idle helper · no work for 3h 2m, the next build starts it again")
  }

  // MARK: What speaks against it

  @Test func `what is up to the person says why it was found and what speaks against it`() throws {
    let scene = Scene.leftBehind(Rules.leftServer, Scene.browser).with {
      $0.sockets = .connecting([(70, 200)])
    }

    #expect(
      try #require(Self.list(scene).yourCall.first).detail
        == "Idle dev server · storefront, no work for 3h 2m, but Example Browser is connected to it "
        + "· port 3000")
  }

  /// The Verdict has the reason of the finding in it, sometimes in other words.
  @Test func `no fact is told twice`() throws {
    func detail(_ scene: Scene) throws -> String {
      try #require(Self.list(scene).yourCall.first).detail
    }

    #expect(
      try detail(.session(.waiting, active: 26))
        == "Idle session · Claude Code in storefront, it has been waiting for your answer for 1d 2h"
    )
    #expect(
      try detail(
        .session(.working, Rules.mcpServer(200, after: 100), Rules.mcpServer(210, after: 9000))
      )
      .hasSuffix(
        ", a newer copy of it runs in the same Session, but nobody can tell which one the "
          + "Session uses"))
    // This says nothing about why the Session was found.
    #expect(
      try detail(
        Scene.session(.idle, active: 30, .make(200, parent: 100, path: "/opt/bin/claude")).with {
          $0.sessions.append(Rules.openSession(200))
        })
        == "Idle session · Claude Code in storefront, no activity for 1d 6h, but the open Session "
        + "\"Rate limiter\" runs in it")
  }

  @Test(arguments: Rules.objections + Rules.severalObjections)
  func `whatever speaks against something is there, and no time twice`(row: Rules.Case) throws {
    let list = Self.list(row.scene)
    let details = list.yourCall.filter { $0.finding.processes.contains { $0.pid == row.pid } }
      .map(\.detail)

    #expect(!details.isEmpty)
    for detail in details {
      let own = detail.prefix { $0 != "\"" }
      let times = own.matches(of: /\d+[dh] \d+[hm]/).map { String($0.output) }
      #expect(Set(times).count == times.count, "\(detail)")
      #expect(!detail.contains("older copy of"), "\(detail)")
      #expect(detail.contains(row.reason.dropFirst().dropLast()), "\(detail)")
      #expect(!detail.hasSuffix("."), "\(detail)")
    }
  }

  // MARK: What nobody can clean up

  @Test func `what has ended already cannot be cleaned up, and says why`() throws {
    let list = Self.list(
      .session(.working, .make(200, parent: 100, path: "/opt/bin/worker", zombie: true)))
    let row = try #require(list.yourCall.first)

    #expect(!row.finding.canCleanUp)
    #expect(
      row.detail
        == "Ownerless leftover · storefront, it has ended already and waits for Claude Code to "
        + "collect it")
  }

  // MARK: What is kept

  @Test func `what was kept with one click is one thing`() {
    let (one, two) = (Self.left(200, "importer"), Self.left(210, "exporter"))
    let worker = ProcessRecord.make(201, parent: 200, path: "/opt/bin/worker")
    let list = Self.list(
      Scene.leftBehind(one, worker, two).with {
        $0.kept =
          Self.keep(one, worker, since: Scene.ago(hours: 3))
          + Self.keep(two, since: Scene.ago(hours: 1))
      })

    // The one that was kept last comes first, so that no row moves when its memory changes.
    #expect(list.kept.map(\.name) == ["exporter", "importer"])
    #expect(list.kept.map(\.processes) == [[two.key], [one.key, worker.key]])
  }

  /// It has the name of the row a person has clicked, and one more click gives all of it back.
  @Test func `what runs in something kept is a part of it`() throws {
    let scene = KeptTests.left.with {
      $0.kept = KeptTests.marks(on: KeptTests.npm, in: KeptTests.left)
    }
    let list = Self.list(scene)

    #expect(list.canGo.isEmpty)
    #expect(list.yourCall.isEmpty)
    #expect(list.kept.map(\.name) == ["npm run dev"])
    #expect(list.kept.map(\.memory) == [Format.memory(710 * Self.megabyte)])
    #expect(
      list.kept.map { Set($0.processes) }
        == [[KeptTests.npm.key, KeptTests.server.key, KeptTests.helper.key]])
    #expect(
      try #require(list.kept.first).detail.hasPrefix(
        "Ownerless leftover · storefront, its Session ended 5h 2m ago · kept since today "))
  }

  /// Nobody has marked the new server, and it stays for as long as npm is kept.
  @Test func `what something kept has started since is a part of it as well`() {
    let list = Self.list(KeptTests.restarted)

    #expect(list.canGo.isEmpty)
    #expect(list.yourCall.isEmpty)
    #expect(list.kept.map(\.name) == ["npm run dev"])
    #expect(list.kept.map(\.memory) == [Format.memory(710 * Self.megabyte)])
    #expect(list.kept.map(\.processes) == [[KeptTests.npm.key]])
    #expect(Self.list(KeptTests.restarted.with { $0.kept = [] }).canGo.count == 2)
  }

  /// The shell above it was kept earlier and by itself.
  @Test func `it is a part of the nearest thing above it`() {
    let shell = ProcessRecord.make(90, path: "/bin/zsh", footprint: 3 * Self.megabyte)
    let list = Self.list(
      KeptTests.restarted.with {
        $0.processes.append(shell)
        $0.parents = [200: 90]
        $0.kept.append(KeptTests.mark(shell, "zsh", hoursAgo: 2))
      })

    #expect(list.kept.map(\.name) == ["npm run dev", "zsh"])
    #expect(
      list.kept.map(\.memory) == [710, 3].map { Format.memory($0 * Self.megabyte) })
  }

  /// npm works again. The server below it is Stale all the same, and nobody has asked about that.
  @Test func `what is not Stale itself does not go by what is below it`() throws {
    let scene = KeptTests.left.with {
      $0.kept = KeptTests.marks(on: KeptTests.npm, in: KeptTests.left)
    }
    let below = scene.findings.filter { !$0.processes.contains(KeptTests.npm.key) }
    let thing = try #require(Self.list(scene, of: below).kept.first)

    #expect(below.count == 1)
    #expect(thing.name == "npm run dev")
    #expect(thing.detail.hasPrefix("Not Stale right now · kept since today "))
    #expect(thing.memory == Format.memory(710 * Self.megabyte))
  }

  @Test func `a kept finding says what it is and since when it is kept`() throws {
    let scene = Scene.leftBehind(Rules.leftServer).with {
      $0.kept = Self.keep(Rules.leftServer, since: Scene.ago(hours: 1))
      $0.sockets = SocketTable(listeners: [Listener(pid: 200, port: 3000, reach: .thisMac)])
    }
    let since = Format.timeOfDay(
      Scene.ago(hours: 1), calendar: MomentWordingTests.calendar(),
      locale: MomentWordingTests.british)

    #expect(
      try #require(Self.list(scene).kept.first).detail
        == "Idle dev server · storefront, no work for 3h 2m · port 3000 · kept since today \(since)"
    )
  }

  @Test func `what is not Stale any more goes by its topmost process`() throws {
    let server = ProcessRecord.make(
      200, path: "/opt/bin/example", footprint: 30 * Self.megabyte)
    let worker = ProcessRecord.make(
      201, parent: 200, path: "/opt/bin/worker", footprint: 10 * Self.megabyte)
    let scene = Scene(processes: [server, worker], kept: Self.keep(worker, server))
    let row = try #require(Self.list(scene).kept.first)

    #expect(scene.findings.isEmpty)
    #expect(row.name == "example")
    #expect(row.memory == Format.memory(40 * Self.megabyte))
    #expect(row.detail.hasPrefix("Not Stale right now · kept since today "))
  }

  /// Nothing tells them apart when they were kept at the same moment, or when one has come apart
  /// since. So none may vanish behind the other.
  @Test func `one thing with several findings in it names each of them`() throws {
    let processes = [
      Self.left(200, "one"), Self.left(210, "two", holding: 9 * Self.megabyte),
      Self.left(220, "three"), Self.left(230, "four"),
    ]
    func kept(_ count: Int) throws -> CleanupList.KeptThing {
      let some = processes.prefix(count)
      let scene = Scene.leftBehind().with {
        $0.processes = Array(some)
        $0.kept = some.flatMap { Self.keep($0) }
      }
      let list = Self.list(scene)
      #expect(list.kept.count == 1)
      return try #require(list.kept.first)
    }

    #expect(try kept(2).name == "two, one")
    #expect(try kept(4).name == "two, four and 2 more")
    #expect(try kept(2).detail.hasPrefix("Ownerless leftover · kept since today "))
    #expect(try kept(2).memory == Format.memory(9 * Self.megabyte))
  }
}
