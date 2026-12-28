import AAMCore
import Foundation
import Testing

/// A rule ends nothing that the app would not offer a person at the same look, and nothing at all
/// while nobody would learn of it.
struct AutomaticCleanupOfferTests {
  typealias Mac = WatchedMac
  typealias Scene = VerdictScene

  // MARK: What the app offers

  @Test func `a leftover nobody needs is offered to a person and ends`() {
    var mac = Mac.leftover.with { $0.offer = .whatCanGo }

    #expect(mac.rest(minutes: 30).ending == [200])
  }

  @Test func `only what can go is offered`() {
    let kept = ProcessRecord.make(
      205, path: Mac.node, arguments: ["node", "jobs/export.mjs"], cwd: Scene.storefront,
      markers: Scene.markerOfGone)
    let scene = Scene.leftBehind(Mac.script, Mac.server, kept, Scene.browser).with {
      $0.kept = [Kept(key: kept.key, name: "node", since: Scene.now)]
      $0.sockets = .connecting([(70, 210)])
    }

    #expect(Set(scene.findings.flatMap(\.processes).map(\.pid)) == [200, 205, 210])
    #expect(scene.profiler.canGo.map(\.processes) == [[Mac.script.key]])
  }

  /// A server that only its folder is known by, in a Project with an open Session.
  static func besideSession(_ state: SessionState, active hours: Double = 0) -> Mac {
    let live = Scene.session(state, active: hours)
    let server = ProcessRecord.make(
      210, path: Mac.node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront)
    return WatchedMac(server).with {
      $0.processes += live.processes
      $0.sessions = live.sessions
      $0.offer = .whatCanGo
    }
  }

  @Test func `a server waits for its Project, and its own time runs meanwhile`() {
    var mac = Self.besideSession(.working)

    #expect(
      mac.rest(minutes: 8 * 60).obstacles(to: 210) == [
        .projectInUse(name: "storefront", workedAgo: nil)
      ])

    // The Session is done. Two hours later the app offers the server to a person as well.
    mac.sessions = Self.besideSession(.idle, active: -8).sessions
    #expect(
      mac.rest(minutes: 20).obstacles(to: 210) == [
        .projectInUse(name: "storefront", workedAgo: .seconds(1200))
      ])
    #expect(mac.rest(minutes: 99).order == nil)
    #expect(mac.rest(minutes: 1).ending == [210])
  }

  @Test func `a longer threshold holds a rule back`() {
    var mac = Mac.devServer.with {
      $0.offer = .whatCanGo
      $0.thresholds.idleDevServer = .seconds(24 * 3600)
    }

    // It has done nothing for 3h 2m when somebody begins to watch it.
    #expect(
      mac.rest(minutes: 9 * 60).obstacles(to: 210) == [.belowThreshold(.seconds(24 * 3600))])
  }

  @Test func `a longer threshold for leftovers holds a rule back`() {
    var mac = Mac.leftover.with {
      $0.offer = .whatCanGo
      $0.thresholds.orphan = .seconds(24 * 3600)
    }

    #expect(mac.rest(minutes: 60).obstacles(to: 200) == [.belowThreshold(.seconds(24 * 3600))])
  }

  /// Nothing says whose the other one is, so the app does not offer to end it.
  @Test func `what would end with it has to be offered as well`() {
    var mac = WatchedMac(
      .make(
        210, path: Mac.node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront),
      .make(211, parent: 210, path: "/opt/bin/gopls", cwd: "/elsewhere")
    ).with {
      $0.offer = .whatCanGo
      $0.rules.devServersAfter = .seconds(1800)
    }

    #expect(mac.rest(minutes: 45).obstacles(to: 210) == [.endsMore(name: "gopls")])
  }

  /// All it runs has the marker of the Session that has ended, also what a person has added.
  @Test func `what supervisord runs is left to a person`() {
    let supervisord = VerdictRulesTests.leftSupervisord
    var mac = WatchedMac(supervisord, VerdictRulesTests.runs(200, for: 60)).with {
      $0.offer = .whatCanGo
    }
    var empty = WatchedMac(supervisord).with { $0.offer = .whatCanGo }

    let judgement = mac.rest(minutes: 9 * 60)
    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 60) == [.notOffered])
    #expect(empty.rest(minutes: 30).ending == [60])
  }

  /// It works for others, and it may end with whoever has started it.
  @Test func `what has started an engine is left to a person`() {
    let engine = ProcessRecord.make(
      300, parent: 60, path: "/opt/bin/opencode", arguments: ["opencode", "serve"])
    var mac = WatchedMac(VerdictRulesTests.leftPM2, engine).with {
      $0.offer = .whatCanGo
      $0.engines = [Engine(root: engine.key, harness: .openCode, comesBack: false)]
    }
    var empty = WatchedMac(VerdictRulesTests.leftPM2).with { $0.offer = .whatCanGo }

    #expect(mac.rest(minutes: 9 * 60).obstacles(to: 60) == [.notOffered])
    #expect(empty.rest(minutes: 30).ending == [60])
  }

  /// What a person has chosen to keep is not offered to them either.
  @Test func `one reason is not told twice`() {
    var mac = Mac.leftover.with {
      $0.offer = .whatCanGo
      $0.kept = [Mac.script.key]
    }

    #expect(mac.rest(minutes: 30).obstacles(to: 200) == [.kept])
  }

  // MARK: Live Sessions

  static func session(of harness: HarnessID, _ more: ProcessRecord...) -> Mac {
    let window = ProcessRecord.make(
      100, path: harness == .openCode ? "/opt/bin/opencode" : "/opt/bin/claude",
      cwd: Scene.storefront, terminal: true)
    return WatchedMac(window).with {
      $0.processes += more
      $0.sessions = [
        .make(
          "a", root: window, harness: harness, project: Scene.storefront,
          title: "Checkout redesign", state: .idle, lastActivity: Scene.ago(hours: 5),
          markers: ["ID": ["a", "helper"]])
      ]
    }
  }

  /// An agent a Session has started marks what it runs with a value of its own.
  @Test(arguments: ["a", "helper"])
  func `a detached server of an open Session is left, and its Session named`(marker: String) {
    let server = ProcessRecord.make(
      210, path: Mac.node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront,
      markers: ["ID": marker])
    var mac = Self.session(of: .openCode, server)

    #expect(
      mac.rest(minutes: 9 * 60).obstacles(to: 210) == [.openSession(title: "Checkout redesign")])
  }

  /// Whoever closes a window may be back in half a minute to go on with the same Session.
  @Test func `the time in an open Session does not count once that is closed`() {
    let server = ProcessRecord.make(
      210, path: Mac.node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront,
      markers: ["ID": "a"])
    var mac = Self.session(of: .openCode, server)
    mac.rest(minutes: 9 * 60)
    mac.sessions = []
    mac.end(100)
    mac.memory.sessions[SessionID(harness: .openCode, value: "a")] = Memory.PastSession(
      project: Project(root: Scene.storefront), title: nil, markers: ["ID": ["a"]],
      lastSeenAt: mac.now, endedAt: mac.now)
    mac.look(after: 60)

    #expect(mac.rest(minutes: 8 * 60 - 1).order == nil)
    #expect(mac.rest(minutes: 1).ending == [210])
  }

  @Test func `the time in which an engine may have used it does not count either`() {
    var mac = Mac.leftover.with { $0.startEngine(marked: Scene.markerOfGone) }
    mac.rest(minutes: 45)
    mac.end(50)
    mac.engines = []
    mac.look(after: 60)

    #expect(mac.rest(minutes: 29).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  /// A person may end a window whose own server keeps up with those of other windows. For a rule
  /// that makes no difference, because it takes nothing of a Session.
  @Test func `the window of a Session is no candidate, whatever its server does`() {
    let server = ProcessRecord.make(
      110, parent: 100, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--stdio"],
      cwd: Scene.storefront)
    var mac = Self.session(of: .openCode, server).with {
      $0.offer = .whatCanGo
      $0.thresholds.idleSession = .seconds(3600)
    }

    let judgement = mac.rest(minutes: 9 * 60, every: 60) { $0.work(110) }
    #expect(judgement == AutomaticCleanup.Judgement())
  }

  // MARK: Nobody would learn of it

  @Test func `nothing ends while macOS does not show what the app has to say`() {
    var mac = Mac.leftover.with { $0.canNotify = false }

    let judgement = mac.rest(minutes: 45)
    #expect(judgement.order == nil)
    #expect(judgement.pause == .notificationsOff)
    #expect(judgement.held.isEmpty)
    // The time has gone on.
    mac.canNotify = true
    #expect(mac.look().ending == [200])
  }

  @Test func `nothing ends while nobody can tell what a person keeps`() {
    var mac = Mac.leftover
    mac.rest(minutes: 20)
    mac.kept = nil
    mac.canNotify = false

    let judgement = mac.rest(minutes: 45)
    #expect(judgement.pause == .dataUnavailable)
    #expect(
      judgement.obstacles(to: 200) == [.quiet(for: .seconds(1200), of: .seconds(1800))])
    mac.kept = []
    mac.canNotify = true
    mac.look(after: 60)
    #expect(mac.rest(minutes: 9).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  @Test func `a rule that is off says nothing, and begins anew when it is on again`() {
    var mac = Mac.leftover
    mac.rest(minutes: 29)
    let rules = mac.rules
    mac.rules.enabled = []
    mac.canNotify = false
    #expect(mac.look() == AutomaticCleanup.Judgement())

    mac.rules = rules
    mac.canNotify = true
    #expect(mac.rest(minutes: 30).order == nil)
    #expect(mac.rest(minutes: 1).ending == [200])
  }

  @Test func `each rule takes only what it is there for`() {
    var mac = WatchedMac(Mac.script, Mac.server).with {
      $0.rules = CleanupRules(
        enabled: [.idleDevServers], leftoversAfter: .seconds(600), devServersAfter: .seconds(1800))
    }

    #expect(mac.rest(minutes: 30).ending == [210])
  }

  /// Candidates for a rule that was switched off a moment ago, say.
  @Test func `what no rule is on for is left, whoever has found it`() {
    let finding = Scene.leftBehind(Mac.script).findings
    var mac = Mac.leftover.with {
      $0.given = finding
      $0.rules.enabled = [.idleDevServers]
    }

    #expect(finding.count == 1)
    #expect(mac.rest(minutes: 45) == AutomaticCleanup.Judgement())
  }
}
