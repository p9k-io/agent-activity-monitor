import AAMCore
import Foundation
import Testing

/// How long something has been quiet holds only for the circumstances it was quiet in: what it
/// consists of, whose it is or was, and who is connected with whom.
struct AutomaticCleanupCircumstancesTests {
  typealias Mac = WatchedMac
  typealias Scene = VerdictScene
  typealias Together = AutomaticCleanupTogetherTests

  /// Something about two leftovers that is different from one look to the next, although neither
  /// of them has done anything.
  struct Change: Sendable, CustomTestStringConvertible {
    let testDescription: String
    /// Whose time begins anew.
    let concerned: Set<Int32>
    let before: @Sendable (inout Mac) -> Void
    let after: @Sendable (inout Mac) -> Void

    init(
      _ description: String, of concerned: Set<Int32>,
      from before: @escaping @Sendable (inout Mac) -> Void = { _ in },
      to after: @escaping @Sendable (inout Mac) -> Void
    ) {
      testDescription = description
      self.concerned = concerned
      self.before = before
      self.after = after
    }
  }

  /// A leftover of a Session whose end the app has not seen.
  static let unseen = ProcessRecord.make(
    200, path: Mac.node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront,
    markers: ["ID": "late"])

  static func started(by parent: Int32) -> ProcessRecord {
    Together.left(200, parent: parent, "jobs/import.mjs")
  }

  static let changes: [Change] = [
    Change("two of them connect with each other", of: [200, 205]) { $0.connect(200, to: 205) },
    Change("two of them are not connected any more", of: [200, 205]) {
      $0.connect(200, to: 205)
    } to: {
      $0.disconnect()
    },
    Change("two of them are joined by a pipe", of: [200, 205]) {
      $0.sockets = .piping([(from: 200, to: 205)])
    },
    Change("the pipe between two of them is closed", of: [200, 205]) {
      $0.sockets = .piping([(from: 200, to: 205)])
    } to: {
      $0.disconnect()
    },
    // Whom either of them is connected with as a whole stays the same.
    Change("one of them connects with something else in the other one as well", of: [200, 205]) {
      $0.processes += [
        .make(201, parent: 200, path: "/opt/bin/worker"),
        .make(206, parent: 205, path: Scene.storefront + "/bin/server"),
      ]
      $0.connect(200, to: 205)
      $0.connect(201, to: 206)
    } to: {
      $0.connect(200, to: 206)
    },
    Change("another process takes the place of the one it was connected with", of: [200, 205]) {
      $0.connect(200, to: 205)
    } to: {
      $0.end(205)
      $0.processes.append(Together.exporter.restarted)
    },
    Change("something in it comes", of: [200]) {
      $0.processes.append(.make(201, parent: 200, path: "/opt/bin/worker"))
    },
    Change("something in it goes", of: [200]) {
      $0.processes.append(.make(201, parent: 200, path: "/opt/bin/worker"))
    } to: {
      $0.end(201)
    },
    // The server is somebody's only because of its folder, and what runs elsewhere is nobody's.
    Change("something goes from a server that is known by its folder", of: [210]) {
      $0.processes += [
        .make(210, path: Mac.node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront),
        .make(211, parent: 210, path: "/opt/bin/worker", cwd: "/"),
      ]
    } to: {
      $0.end(211)
    },
    Change("whoever has started it ends", of: [200]) {
      $0.processes[0] = started(by: 60)
      $0.processes.append(.make(60, path: "/usr/bin/make", arguments: ["make", "import"]))
    } to: {
      $0.end(60)
      $0.processes[0] = started(by: 1)
    },
    Change("it becomes known whose it was", of: [200]) {
      $0.processes[0] = unseen
    } to: { mac in
      mac.memory.sessions[SessionID(harness: .claudeCode, value: "late")] = Memory.PastSession(
        project: Project(root: Scene.storefront), title: nil, markers: ["ID": ["late"]],
        lastSeenAt: Scene.ago(hours: 5), endedAt: Scene.ago(hours: 5))
    },
  ]

  @Test(arguments: changes)
  func `the time of everybody concerned begins anew when the circumstances change`(
    change: Change
  ) {
    var mac = Together.two.with(change.before)
    mac.rest(minutes: 20)
    change.after(&mac)
    mac.look()

    let ending = mac.rest(minutes: 10).ending
    #expect(Set(ending).isDisjoint(with: change.concerned))
    for pid in ending { mac.end(pid) }
    #expect(Set(mac.rest(minutes: 19).ending).isDisjoint(with: change.concerned))
    #expect(change.concerned.isSubset(of: mac.rest(minutes: 1).ending))
  }

  // MARK: One in the other

  /// For the script they run in it does not matter who of them is connected with whom.
  @Test func `what is around something waits for as long as that`() {
    var mac = Together.two.with {
      $0.processes = [
        Self.started(by: 1), Together.left(201, "jobs/import.mjs"),
        Together.left(210, parent: 200, "scripts/dev.mjs"),
        .make(211, parent: 210, path: Scene.storefront + "/bin/server"),
      ]
      $0.connect(201, to: 210)
    }
    mac.rest(minutes: 20)
    mac.connect(201, to: 211)
    mac.look()

    #expect(
      mac.rest(minutes: 29).held.map(\.finding.processes).map { $0.map(\.pid) } == [
        [200, 201], [210, 211],
      ])
    #expect(mac.rest(minutes: 1).ending == [200, 201, 210, 211])
  }

  /// Until then nobody has agreed that a dev server ends by itself.
  @Test func `a leftover waits for the server in it from the moment the rule for that is on`() {
    var mac = Together.shellWithServer.with {
      $0.rules = CleanupRules(enabled: [.leftovers], devServersAfter: .seconds(1800))
    }
    mac.rest(minutes: 45)
    mac.rules.enabled = Set(CleanupRule.allCases)
    mac.look()

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 210])
  }

  // MARK: Looks that cannot tell

  /// They connected while nobody read who is connected with whom.
  @Test func `the next look that can tell finds a connection that has begun meanwhile`() {
    var mac = Together.two
    mac.rest(minutes: 20)
    mac.sockets = nil
    mac.rest(minutes: 5)
    mac.connect(200, to: 205)
    mac.look()

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205])
  }

  @Test func `the next look that can tell finds a connection that has ended meanwhile`() {
    var mac = Together.two.with { $0.connect(200, to: 205) }
    mac.rest(minutes: 20)
    mac.sockets = nil
    mac.rest(minutes: 5)
    mac.disconnect()
    mac.look()

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205])
  }

  /// A look that knows nothing of a connection has not seen it end.
  @Test func `a connection that nobody can see for a while goes on`() {
    var mac = Together.two.with { $0.connect(200, to: 205) }
    mac.rest(minutes: 20)
    let sockets = mac.sockets
    mac.sockets = nil
    mac.rest(minutes: 5)
    mac.sockets = sockets
    mac.look(after: 60)

    #expect(mac.rest(minutes: 9).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200, 205])
  }

  @Test func `the next look that can tell finds what has come while its owner was in doubt`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.unknownMarkers = ["ID": ["gone"]]
    mac.look()
    mac.processes.append(.make(201, parent: 200, path: "/opt/bin/worker"))
    mac.look()
    mac.unknownMarkers = [:]
    mac.look()

    #expect(mac.rest(minutes: 28).order == nil)
    #expect(mac.rest(minutes: 2).ending == [200, 201])
  }
}
