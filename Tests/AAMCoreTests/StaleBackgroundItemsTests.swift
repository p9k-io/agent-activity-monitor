import AAMCore
import Foundation
import Testing

/// What launchd runs is there on purpose. It is no leftover, no Idle dev server and no Idle helper,
/// whatever else about it looks like one.
struct StaleBackgroundItemsTests {
  typealias Scene = VerdictScene

  /// Something a look at its launchd item alone decides about: a leftover, a server that a Session
  /// left behind, and a helper.
  static let candidates: [(StaleFinding.Kind, path: String, [String], markers: [String: String])] =
    [
      (.ownerlessLeftover, "/opt/bin/node", ["node", "jobs/import.mjs"], ["ID": "gone"]),
      (.idleDevServer, "/opt/bin/node", ["node", "scripts/dev.mjs"], ["ID": "gone"]),
      (.idleHelper, "/opt/bin/adb", ["adb", "fork-server", "server"], [:]),
    ]

  /// The candidate as it hangs below `parent`.
  static func scene(
    _ candidate: (StaleFinding.Kind, path: String, [String], markers: [String: String]),
    below parent: ProcessRecord? = nil, terminal: Bool = false, startedAfter: TimeInterval = 0
  ) -> Scene {
    let process = ProcessRecord.make(
      200, parent: parent?.pid ?? 1, path: candidate.path, arguments: candidate.2,
      cwd: Scene.storefront, startedAfter: startedAfter, terminal: terminal,
      markers: candidate.markers)
    return .leftBehind(process).with { $0.processes += [parent].compactMap(\.self) }
  }

  static let agent = ProcessRecord.make(50, path: "/opt/bin/agent")

  @Test(arguments: candidates)
  func `without launchd in it each of them is found`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    #expect(Self.scene((kind, path, arguments, markers)).findings.map(\.kind) == [kind])
  }

  @Test(arguments: candidates)
  func `what launchd runs under a label is not found, whether it would start it again or not`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    let scene = Self.scene((kind, path, arguments, markers))

    #expect(scene.with { $0.launch = Scene.item(restart: .always) }.findings.isEmpty)
    #expect(scene.with { $0.launch = Scene.item(restart: .never) }.findings.isEmpty)
  }

  @Test(arguments: candidates.dropLast())
  func `nor is what that has started, unless it runs on a terminal`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    let candidate = (kind, path: path, arguments, markers: markers)
    let item = Scene.item(pid: 50)

    #expect(Self.scene(candidate, below: Self.agent).findings.map(\.kind) == [kind])
    #expect(
      Self.scene(candidate, below: Self.agent).with { $0.launch = item }.findings.isEmpty)
    // Somebody sits at that terminal. launchd only runs the program that shows it.
    #expect(
      Self.scene(candidate, below: Self.agent, terminal: true).with { $0.launch = item }
        .findings.map(\.kind) == [kind])
  }

  /// Something that gives what it runs a terminal of its own, and starts a server from there that
  /// has none again.
  static func serverBehindTerminal(markers: [String: String] = [:]) -> Scene {
    Scene.session(
      .idle, active: 5,
      .make(
        50, path: "/opt/bin/hivemind", arguments: ["hivemind", "Procfile"], cwd: Scene.storefront),
      .make(
        51, parent: 50, path: "/opt/bin/node", arguments: ["node", "scripts/all.mjs"],
        cwd: Scene.storefront, terminal: true),
      .make(
        200, parent: 51, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"],
        cwd: Scene.storefront, markers: markers))
  }

  @Test func `a terminal in between does not make it a dev server that nobody needs`() {
    let scene = Self.serverBehindTerminal().with { $0.launch = Scene.item(pid: 50) }

    #expect(scene.findings.isEmpty)
    #expect(scene.verdict(of: 200)?.kind == .yourCall)
    // The marker tells that a Session has started it, from a terminal that launchd shows.
    let marked = Self.serverBehindTerminal(markers: ["ID": "a"])
      .with { $0.launch = Scene.item(pid: 50) }
    #expect(marked.findings.map(\.kind) == [.idleDevServer])
  }

  @Test func `a server with the marker of a live Session is not found either`() {
    let server = ProcessRecord.make(
      200, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront,
      markers: ["ID": "a"])
    let scene = Scene.session(.idle, active: 5, server)

    #expect(scene.findings.map(\.kind) == [.idleDevServer])
    #expect(scene.with { $0.launch = Scene.item(restart: .never) }.findings.isEmpty)
  }

  @Test func `a leftover is not found with what launchd runs below it either`() {
    let left = ProcessRecord.make(
      300, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"], markers: ["ID": "gone"])
    let run = ProcessRecord.make(310, path: "/opt/bin/node", markers: ["ID": "gone"])
    let below = ProcessRecord.make(311, parent: 310, path: "/opt/bin/worker")
    let scene = Scene.leftBehind(left, run, below).with { $0.launch = Scene.item(pid: 310) }

    #expect(scene.findings.map { $0.processes.map(\.pid) } == [[300]])
  }

  // MARK: While launchd has not said

  @Test(arguments: candidates)
  func `what started after launchd was asked may be an item, so it is not found yet`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    // It has run for a day, and launchd was asked an hour before it started.
    let start: TimeInterval = 476 * 3600
    let scene = Self.scene((kind, path, arguments, markers), startedAfter: start)
      .with {
        // When nobody saw the Session end, its leftovers count from their start.
        $0.launch = LaunchState(readAt: epoch.addingTimeInterval(start - 3600))
      }

    #expect(scene.findings.isEmpty)
    #expect(
      scene.with { $0.launch = LaunchState(readAt: epoch.addingTimeInterval(start + 1)) }
        .findings.map(\.kind) == [kind])
  }

  @Test(arguments: candidates.dropLast())
  func `the same holds for what such a process has started`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    let candidate = (kind, path: path, arguments, markers: markers)
    let young = ProcessRecord.make(50, path: "/opt/bin/agent", startedAfter: 1000)
    let old = LaunchState(readAt: epoch.addingTimeInterval(500))

    #expect(Self.scene(candidate, below: young).with { $0.launch = old }.findings.isEmpty)
    #expect(
      Self.scene(candidate, below: young, terminal: true).with { $0.launch = old }
        .findings.map(\.kind) == [kind])
  }

  @Test(arguments: candidates.dropLast())
  func `what something older has started since cannot be an item, so it is found`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    let scene = Self.scene(
      (kind, path: path, arguments, markers: markers), below: Self.agent, startedAfter: 1000)

    #expect(
      scene.with { $0.launch = LaunchState(readAt: epoch.addingTimeInterval(500)) }
        .findings.map(\.kind) == [kind])
  }

  @Test(arguments: candidates)
  func `without any answer nothing right below launchd is found`(
    kind: StaleFinding.Kind, path: String, arguments: [String], markers: [String: String]
  ) {
    let candidate = (kind, path: path, arguments, markers: markers)

    #expect(Self.scene(candidate).with { $0.launch = nil }.findings.isEmpty)
    #expect(Self.scene(candidate, terminal: true).with { $0.launch = nil }.findings.isEmpty)
  }

  // MARK: What this is not about

  @Test(arguments: [
    LaunchState(
      readAt: Scene.now,
      person: .init(labelByPID: [700: "com.apple.CoreSimulator.SimDevice.AAAAAAAA"])),
    LaunchState(readAt: epoch.addingTimeInterval(-10)), nil,
  ])
  func `a forgotten simulator always runs under a label, and is found`(launch: LaunchState?) {
    let simulator = ProcessRecord.make(
      700, path: "/Library/Developer/CoreSimulator/Volumes/x/launchd_sim", cwd: Scene.storefront)
    let scene = Scene.leftBehind(simulator).with { $0.launch = launch }

    #expect(scene.findings.map(\.kind) == [.forgottenInducedLoad])
  }

  @Test(arguments: [Scene.item(pid: 80), LaunchState(readAt: epoch.addingTimeInterval(-10)), nil])
  func `an Idle session is found although launchd runs its terminal`(launch: LaunchState?) {
    let scene = Scene.session(.idle, active: 30).with { $0.launch = launch }

    #expect(scene.findings.map(\.kind) == [.idleSession])
  }

  @Test(arguments: [Scene.item(pid: 80), nil])
  func `an older copy of an MCP server is found although launchd runs its terminal`(
    launch: LaunchState?
  ) {
    let scene = Scene.session(
      .working, VerdictRulesTests.mcpServer(200, after: 100),
      VerdictRulesTests.mcpServer(210, after: 9000)
    ).with { $0.launch = launch }

    #expect(scene.findings.map(\.reason) == [.olderDuplicate(of: 210)])
  }

  // MARK: Asking again

  @Test func `the rules tell when a younger answer of launchd would let them find more`() {
    let left = ProcessRecord.make(
      200, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"], startedAfter: 1000,
      markers: ["ID": "gone"])
    func isWaiting(_ scene: Scene) -> Bool {
      StalenessRules(ownUser: 501).judge(
        scene.reading, memory: scene.knownMemory, launch: scene.launch, now: Scene.now
      ).needsYoungerLaunchState
    }
    let old = LaunchState(readAt: epoch.addingTimeInterval(500))
    let young = LaunchState(readAt: epoch.addingTimeInterval(1500))

    #expect(isWaiting(Scene.leftBehind(left).with { $0.launch = old }))
    #expect(isWaiting(Scene.leftBehind(left).with { $0.launch = nil }))
    #expect(!isWaiting(Scene.leftBehind(left).with { $0.launch = young }))
    // It is no candidate, however young it is.
    #expect(
      !isWaiting(
        Scene(
          processes: [.make(200, path: "/opt/bin/example", startedAfter: 1000)], launch: old)))
  }
}
