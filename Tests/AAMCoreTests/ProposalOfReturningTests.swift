import AAMCore
import Testing

/// What launchd or a process manager may start again is told before it ends, whatever else there is
/// to say about it. Of what is Stale `ProposalOfFindingsTests` tells the same.
struct ProposalOfReturningTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  @Test(arguments: Rules.startedAgain.filter { $0.kind == .comesBack })
  func `what comes back by itself says so`(row: Rules.Case) throws {
    let proposal = try #require(row.scene.proposal(ending: row.pid))

    let startsWithName = ["macOS", "Unity", "PM2"].contains(where: row.reason.hasPrefix)
    let reason =
      startsWithName ? row.reason : row.reason.prefix(1).lowercased() + row.reason.dropFirst()
    #expect(proposal.text("comesBack") == "It comes back: " + reason)
  }

  static let uncertain = Rules.others.filter { $0.reason.hasPrefix(Rules.mayBeScheduled) }

  @Test(arguments: uncertain)
  func `what may come back says so in the words of the Verdict`(row: Rules.Case) throws {
    #expect(
      try #require(row.scene.proposal(ending: row.pid)).cautions
        == [Caution(key: "comesBack", text: row.reason)])
  }

  @Test func `there are cases of that`() { #expect(Self.uncertain.count > 5) }

  /// The Verdict has only one reason, and that is another one then.
  @Test func `it is told as well of what somebody uses`() throws {
    let scene = Rules.on(Scene.item(restart: .never), Rules.example, Scene.browser)
      .with { $0.sockets = .connecting([(70, 200)]) }

    #expect(
      try #require(scene.proposal(ending: 200)).cautions == [
        Caution(key: "client:Example Browser", text: "Example Browser is connected to it."),
        Caution(key: "comesBack", text: Rules.mayBeScheduled + "com.example.sync."),
      ])
  }

  @Test func `a backup that only waits for the network is told to be at work`() throws {
    let scene = Rules.on(Scene.item(restart: .never, every: 600), Rules.example)
      .with { $0.sockets = .callingOut(200) }
    let returning = Caution(
      key: "comesBack",
      text: "It comes back: a background item starts it again every 10 min: com.example.sync.")

    #expect(
      try #require(scene.proposal(ending: 200)).cautions == [
        Caution(key: "busy:example", text: "It is doing its scheduled work right now."), returning,
      ])
    // One that rests has nothing to be stopped in the middle of.
    let resting = scene.with { $0.sockets = SocketTable() }
    #expect(try #require(resting.proposal(ending: 200)).cautions == [returning])
  }

  /// It is there because of the Session, although launchd runs the window.
  @Test func `what a Session has started does not come back with its window`() throws {
    let scene = Scene.session(.idle, active: 2, Rules.importJob).with {
      $0.processes[2] = .make(100, path: "/opt/bin/claude", cwd: Scene.storefront)
      $0.launch = Scene.item(pid: 100, restart: .never)
    }

    #expect(try #require(scene.proposal(ending: 200)).text("comesBack") == nil)
    #expect(
      try #require(scene.proposal(ending: 100)).text("comesBack")
        == Rules.mayBeScheduled + "com.example.sync.")
  }

  @Test func `nor does what an engine runs`() throws {
    let tool = ProcessRecord.make(201, parent: 200, path: "/opt/bin/worker")
    let scene = Rules.engine(runs: 1, tool).with { $0.launch = Scene.item(restart: .afterCrash) }

    #expect(try #require(scene.proposal(ending: 201)).text("comesBack") == nil)
    #expect(
      try #require(scene.proposal(ending: 200)).text("comesBack")
        == Rules.mayBeScheduled + "com.example.sync.")
  }

  /// Each has a label of its own for as long as it runs.
  @Test func `nor does a simulator`() throws {
    let label = "com.apple.CoreSimulator.SimDevice.AAAAAAAA"
    let scene = Rules.on(
      LaunchState(readAt: Scene.now, person: .init(labelByPID: [200: label])),
      .make(200, path: "/opt/sim/usr/libexec/launchd_sim"),
      .make(201, parent: 200, path: "/opt/sim/usr/bin/worker"))

    #expect(try #require(scene.proposal(ending: 201)).text("comesBack") == nil)
  }

  @Test func `nothing is told of what does not end`() throws {
    let scene = Scene(
      processes: [Rules.rootHelper],
      launch: LaunchState(
        readAt: Scene.now, system: .init(labelByPID: [200: "com.example.helper"])))

    let proposal = try #require(scene.proposal(ending: 200))

    #expect(!proposal.canProceed)
    #expect(proposal.cautions == [])
  }

  /// The one that is sure to do it says more.
  @Test func `of a process manager and launchd only the first is told`() throws {
    let scene = Rules.managed(in: Rules.pm2).with {
      $0.launch = Scene.item(pid: 60, restart: .never)
    }

    #expect(
      try #require(scene.proposal(ending: 200)).cautions == [
        Caution(key: "comesBack", text: "It comes back: PM2 starts it again.")
      ])
  }
}
