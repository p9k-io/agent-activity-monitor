import AAMCore
import Foundation
import Testing

/// What the app holds against ending something Stale it tells in every dialog about that, whoever
/// has opened it. Of anything else it has never said that nobody needs it.
struct ProposalOfStaleTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  /// Every way to a dialog that ends these processes.
  func subjects(_ processes: [ProcessRecord.Key], of session: SessionID? = nil)
    -> [CleanupSubject]
  {
    [.request("r1"), .processes(processes), .process(processes[0], withWhatItStarted: true)]
      + [session].compactMap(\.self).map(CleanupSubject.session)
  }

  func dialogs(
    _ scene: Scene, ending processes: [ProcessRecord.Key], of session: SessionID? = nil
  ) throws -> [CleanupProposal] {
    let scene = scene.with {
      $0.requests = [
        CleanupRequest(
          id: "r1", createdAt: Scene.now, requester: nil, reason: "", targets: processes)
      ]
    }
    return try subjects(processes, of: session).map { try #require(scene.proposal(for: $0)) }
  }

  /// Nobody can tell anything for sure: the app was started three minutes ago, and macOS keeps
  /// quiet.
  func inDoubt(_ scene: Scene) -> Scene {
    scene.with { scene in
      for process in scene.processes {
        scene.idle[process.pid] = .idle(since: Scene.ago(minutes: 3), exactly: false)
      }
      scene.keepAwake = nil
      scene.mayRunMachines = nil
    }
  }

  static let doubts = [
    "macOS does not say whether it keeps this Mac awake.",
    "macOS does not say whether a virtual machine may run in it.",
  ]

  @Test func `an Idle session has the same doubts in every dialog`() throws {
    let scene = inDoubt(.session(.idle, active: 30))
    let finding = try #require(scene.findings.first)
    let cleanUp = try #require(scene.proposal(for: .findings([FindingReference(finding)])))

    #expect(
      cleanUp.cautions.map(\.text)
        == ["The app has seen \"Checkout redesign\" idle for only 3 min."] + Self.doubts)
    for dialog in try dialogs(scene, ending: finding.processes, of: finding.session) {
      let name = dialog.id.hasPrefix("session:") ? "Checkout redesign" : "Claude Code"
      #expect(
        dialog.cautions.map(\.text).filter { !$0.hasPrefix("This ends the whole Session") }
          == ["The app has seen \"\(name)\" idle for only 3 min."] + Self.doubts)
    }
  }

  @Test func `what nobody needs to be Stale is ended without such doubts`() throws {
    let importJob = ProcessRecord.make(200, path: "/opt/bin/worker", cwd: Scene.storefront)
    let own = inDoubt(Scene(processes: [importJob]))
    let session = inDoubt(.session(.idle, active: 2))

    #expect(own.findings.isEmpty && session.findings.isEmpty)
    for dialog in try dialogs(own, ending: [importJob.key]) {
      #expect(dialog.keys.filter { $0 != "nowhere" } == [])
    }
    for dialog in try dialogs(session, ending: [Scene.window.key], of: session.id("a")) {
      #expect(dialog.keys.filter { !$0.hasPrefix("inside:") } == [])
    }
  }

  @Test func `of several processes only those that are Stale are doubted`() throws {
    let other = ProcessRecord.make(210, path: "/opt/bin/other")
    let scene = Scene.leftBehind(Rules.left, other).with {
      $0.idle = [200: .notWatched, 210: .notWatched]
    }

    let dialog = try #require(scene.proposal(for: .processes([Rules.left.key, other.key])))

    #expect(
      dialog.cautions.map(\.text) == ["Nobody has watched whether \"import.mjs\" still works."])
  }

  // MARK: What else ends

  @Test func `what a process manager runs for others is told as well`() throws {
    for dialog in try dialogs(Rules.sharedPM2, ending: [Rules.leftPM2.key]) {
      #expect(
        dialog.cautions.filter { $0.key != "nowhere" }.map(\.text)
          == ["invoices/server.js runs in it and ends too."])
    }
  }

  /// It stops all it runs when it is asked to exit, so that is told when it ends alone as well. A
  /// package runner hands on to it that it was asked.
  @Test(arguments: [(Rules.withPrograms, Int32(60)), (Rules.withRunner, Int32(50))])
  func `that supervisord keeps programs running is told however it ends`(
    scene: Scene, pid: Int32
  ) throws {
    let process = try #require(scene.reading.tree.process(pid))
    let programs = Caution(
      key: "programs", text: "It keeps programs running, and nobody can tell who added them.")
    let alone = try #require(scene.proposal(ending: pid, alone: true))

    #expect(alone.signalled == [pid])
    for dialog in try dialogs(scene, ending: [process.key]) + [alone] {
      #expect(dialog.cautions.filter { $0.key != "nowhere" } == [programs])
    }
    let program = try #require(scene.proposal(ending: 200))
    #expect(program.text("programs") == nil)
    #expect(program.text("comesBack") == "It comes back: supervisord starts it again.")
  }

  /// The terminal goes on, and a person may have started any of it there.
  @Test(arguments: [(Rules.withTerminals, Int32(52)), (Rules.withServerInTerminal, Int32(53))])
  func `that somebody may work in the same terminals is told however it ends`(
    scene: Scene, pid: Int32
  ) throws {
    let process = try #require(scene.reading.tree.process(pid))
    let there = Caution(
      key: "inTerminals:tmux",
      text: "It runs in tmux, and nobody can tell whether somebody works there.")
    let alone = try #require(scene.proposal(ending: pid, alone: true))

    for dialog in try dialogs(scene, ending: [process.key]) + [alone] {
      #expect(dialog.cautions.filter { $0.key != "nowhere" } == [there])
    }
  }

  @Test func `where all terminals end, it is enough to tell of those`() throws {
    let all = try #require(Rules.withTerminals.proposal(ending: 50))
    let shell = try #require(Rules.withTerminals.proposal(ending: 51))

    #expect(all.keys == ["terminals"])
    #expect(shell.keys == ["inTerminals:tmux"])
  }

  @Test func `whoever ends something in terminals of their own knows what they do there`() throws {
    let scene = Scene(processes: [
      .make(50, path: "/opt/bin/tmux"), .make(51, parent: 50, path: "/bin/zsh", terminal: true),
      .make(52, parent: 51, path: "/opt/bin/nvim", terminal: true),
    ])

    #expect(try #require(scene.proposal(ending: 52)).cautions == [])
  }

  /// It works, so the finding cannot go. That is no reason to call a part of it something else.
  @Test func `what was found together is no news`() throws {
    let worker = ProcessRecord.make(201, parent: 200, path: "/opt/bin/worker")
    let scene = Scene.leftBehind(Rules.left, worker).with {
      $0.idle[201] = .busy(since: Scene.ago(hours: 1))
    }

    for dialog in try dialogs(scene, ending: [Rules.left.key]) {
      #expect(dialog.cautions.map(\.text) == ["worker is working right now."])
    }
  }

  @Test func `nor is what goes on because only one process ends`() throws {
    let dialog = try #require(Rules.sharedPM2.proposal(ending: 60, alone: true))

    #expect(dialog.signalled == [60])
    #expect(dialog.cautions == [])
  }

  @Test func `whatever a person ends that is not Stale takes along what it has started`() throws {
    let scene = Scene(
      processes: Rules.sharedPM2.processes.map { process in
        .make(
          process.pid, parent: process.parentPID, path: process.executablePath,
          arguments: process.arguments, cwd: process.workingDirectory)
      })

    for dialog in try dialogs(scene, ending: [scene.processes[0].key]) {
      #expect(dialog.keys.filter { $0 != "nowhere" } == [])
    }
  }

  /// The package manager in between has to stay, and so a person can point at both sides of it.
  @Test func `a process manager that ends as well starts nothing again`() throws {
    let scene = Rules.throughNPM(Rules.pm2).with { $0.protected = [61] }
    let (manager, server) = (scene.processes[0].key, scene.processes[3].key)

    let alone = try #require(scene.proposal(for: .processes([server])))
    let both = try #require(scene.proposal(for: .processes([manager, server])))

    #expect(alone.text("comesBack") == "It comes back: PM2 starts it again.")
    #expect(both.signalled == [60, 200])
    #expect(both.text("comesBack") == nil)
  }

  @Test func `that the app runs in it is told in every dialog that ends something`() throws {
    let finding = try #require(Rules.withApp.findings.first)

    let dialogs = try dialogs(inDoubt(Rules.withApp), ending: finding.processes)

    #expect(dialogs.map(\.signalled) == [[202], [202], []])
    for dialog in dialogs.prefix(2) {
      #expect(
        dialog.cautions.map(\.text).prefix(1) == [
          "Agent Activity Monitor runs in it, so that part is left alone."
        ])
    }
    // Where nothing ends there is nothing to doubt.
    #expect(dialogs[2].cautions == [])
  }
}
