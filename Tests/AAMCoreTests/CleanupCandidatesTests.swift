import AAMCore
import Foundation
import Testing

/// What a Cleanup rule watches, so that it can tell how long that has done nothing.
struct CleanupCandidatesTests {
  typealias Scene = VerdictScene

  static let both = Set(CleanupRule.allCases)
  static let node = "/opt/bin/node"
  static let ofGone = Scene.markerOfGone

  static let script = ProcessRecord.make(
    200, path: node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront,
    markers: ofGone)
  static let server = ProcessRecord.make(
    210, path: node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront,
    markers: ofGone)
  /// Nothing but its folder tells where it belongs.
  static let unmarked = ProcessRecord.make(
    220, path: node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront)

  func candidates(
    of scene: Scene, for rules: Set<CleanupRule> = both, thresholds: StaleThresholds = .init()
  ) -> [StaleFinding] {
    asked(scene, for: rules, thresholds: thresholds).findings
  }

  func asked(
    _ scene: Scene, for rules: Set<CleanupRule> = both, thresholds: StaleThresholds = .init()
  ) -> (findings: [StaleFinding], needsYoungerLaunchState: Bool) {
    StalenessRules(ownUser: 501, thresholds: thresholds).candidates(
      for: rules, in: scene.reading, memory: scene.knownMemory, launch: scene.launch,
      now: Scene.now)
  }

  @Test func `each rule watches only what it is there for`() {
    let scene = Scene.leftBehind(Self.script, Self.server)

    #expect(candidates(of: scene, for: []).isEmpty)
    #expect(candidates(of: scene, for: [.leftovers]).map { $0.processes.map(\.pid) } == [[200]])
    #expect(
      candidates(of: scene, for: [.idleDevServers]).map { $0.processes.map(\.pid) } == [[210]])
    #expect(Set(candidates(of: scene).map(\.kind)) == [.ownerlessLeftover, .idleDevServer])
  }

  @Test func `a leftover is watched as soon as its Session has ended`() {
    let scene = Scene(processes: [Self.script]).with {
      $0.remember("gone", endedAt: Scene.ago(minutes: 0.5))
    }

    #expect(scene.findings.isEmpty)
    #expect(candidates(of: scene).map(\.title) == ["import.mjs"])
  }

  @Test func `a server is watched as soon as it does nothing`() {
    let scene = Scene.leftBehind(Self.server).with {
      $0.idle[210] = .idle(since: Scene.ago(minutes: 1), exactly: true)
    }

    #expect(scene.findings.isEmpty)
    #expect(candidates(of: scene).map(\.kind) == [.idleDevServer])
    #expect(candidates(of: scene.with { $0.idle[210] = .busy(since: nil) }).isEmpty)
  }

  /// Otherwise every message in the Project would begin its time anew.
  @Test func `a server known by its folder is watched while others work in its Project`() {
    let scene = Scene.session(.working, Self.unmarked)

    #expect(scene.findings.isEmpty)
    #expect(candidates(of: scene).map { $0.processes.map(\.pid) } == [[220]])
  }

  /// It is there to tell why the rule leaves it, so it is there when a person sees it.
  @Test func `a server of a live Session is one once a person is told about it`() {
    let own = ProcessRecord.make(
      230, parent: 100, path: Self.node, arguments: ["node", "scripts/dev.mjs"])
    let scene = Scene.session(.idle, active: 5, own)

    #expect(candidates(of: scene).map(\.session) == [Scene.gone.with("a")])
    #expect(
      candidates(of: scene, thresholds: StaleThresholds(idleDevServer: .seconds(4 * 3600))).isEmpty)
    // The whole Session is what a person is told about by then.
    #expect(candidates(of: Scene.session(.idle, active: 30, own)).isEmpty)
  }

  @Test func `nothing else that is Stale is watched`() {
    let simulator = ProcessRecord.make(
      240, path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd",
      cwd: Scene.storefront)
    let helper = ProcessRecord.make(
      250, path: "/opt/bin/adb", arguments: ["adb", "fork-server", "server"])
    let ended = ProcessRecord.make(260, parent: 100, path: Self.node, zombie: true)
    let copies = [270, 271].map {
      ProcessRecord.make(
        $0, parent: 100, path: "/opt/bin/files-mcp", startedAfter: TimeInterval($0) * 600)
    }
    let resting = Scene.session(.idle, active: 5, simulator, helper, ended).with {
      $0.processes += copies
    }
    #expect(
      Set(resting.findings.map(\.kind))
        == [.forgottenInducedLoad, .idleHelper, .ownerlessLeftover])
    #expect(candidates(of: resting).isEmpty)

    let forgotten = Scene.session(.idle, active: 30)
    #expect(forgotten.findings.map(\.kind) == [.idleSession])
    #expect(candidates(of: forgotten).isEmpty)
  }

  // MARK: What launchd runs

  @Test func `induced load does not change what rules watch or ask launchd to refresh`() {
    let simulator = ProcessRecord.make(
      240, path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd",
      cwd: Scene.storefront)
    let base = Scene.leftBehind(Self.script, Self.server)
    let mixed = base.with { $0.processes.append(simulator) }
    #expect(mixed.findings.contains { $0.kind == .forgottenInducedLoad })
    for rules in [Self.both, [.leftovers], [.idleDevServers]] {
      let expected = asked(base, for: rules)
      let actual = asked(mixed, for: rules)
      #expect(actual.findings == expected.findings)
      #expect(actual.needsYoungerLaunchState == expected.needsYoungerLaunchState)
    }
  }

  @Test(arguments: [script, server])
  func `what launchd runs is not watched`(process: ProcessRecord) {
    let scene = Scene.leftBehind(process)

    #expect(candidates(of: scene).count == 1)
    #expect(candidates(of: scene.with { $0.launch = Scene.item(pid: process.pid) }).isEmpty)
  }

  /// A rule measures from the first quiet moment, long before a person is told about it.
  @Test func `what may be run by launchd asks for a younger answer at once`() {
    let start: TimeInterval = 499.9 * 3600
    let young = ProcessRecord.make(
      210, path: Self.node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront,
      startedAfter: start, markers: Self.ofGone)
    let scene = Scene.leftBehind(young).with {
      $0.idle[210] = .idle(since: Scene.ago(minutes: 1), exactly: true)
      $0.launch = LaunchState(readAt: epoch.addingTimeInterval(start - 60))
    }

    let (found, needsYoungerLaunchState) = asked(scene)

    #expect(found.isEmpty)
    #expect(needsYoungerLaunchState)
    #expect(!asked(scene.with { $0.launch = LaunchState(readAt: Scene.now) }).1)
  }
}

extension SessionID {
  /// Another Session of the same Harness.
  fileprivate func with(_ value: String) -> SessionID {
    SessionID(harness: harness, value: value)
  }
}
