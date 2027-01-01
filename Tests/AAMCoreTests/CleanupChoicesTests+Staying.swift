import AAMCore
import Foundation
import Testing

/// What a menu offers when something of a group has to stay. What a choice would touch decides that,
/// and not everything that shares the name.
extension CleanupChoicesTests {
  /// A part of the browser that somebody has installed to run as root.
  static let updater = ProcessRecord.make(
    69, path: "/Applications/Example Browser.app/Contents/Library/Updater", user: 0)

  // MARK: One thing

  @Test func `an application can quit although a part of it runs as root`() throws {
    let scene = Scene(processes: [Self.updater, Scene.browser, ProposalOfGroupTests.helper])

    let choices = try Self.choices(scene, with: 69)

    #expect(choices.end == Choice("Quit…"))
    #expect(choices.slowDown == Choice("Slow Down"))
    #expect(choices.shown == Scene.browser.key)
  }

  /// Quitting the application stops the machine. To slow it down somebody has to touch it.
  @Test func `a machine that runs as root stops with its application, and stays as fast as it is`()
    throws
  {
    let scene = ProposalOfMachineTests.docker.with {
      $0.processes = $0.processes.map { $0.pid == 200 ? $0.with(user: 0) : $0 }
    }

    let choices = try Self.choices(scene)

    #expect(choices.end == Choice("Quit…"))
    #expect(choices.slowDown == Choice("Slow Down", obstacle: Self.leaveIt.reason))
  }

  /// It would be the main process that is asked to quit, so its reason is the one that counts, and
  /// not that of the first one in the row that has to stay.
  @Test func `an application whose main process has to stay says why that is so`() throws {
    let contents = "/Applications/Agent Activity Monitor.app/Contents"
    let scene = Scene(processes: [
      .make(199, path: "\(contents)/Library/Updater", user: 0),
      .make(200, path: VerdictRulesTests.app), .make(201, path: "\(contents)/XPCServices/Example"),
    ]).with { $0.protected = [200] }

    let choices = try Self.choices(scene)

    let itself = "This is Agent Activity Monitor itself."
    #expect(choices.end == Choice("Quit…", obstacle: itself))
    #expect(choices.slowDown == Choice("Slow Down", obstacle: itself))
    #expect(!choices.isSeveralThings)
  }

  @Test func `a Session without a window has the same reasons when a tool of it runs as root`()
    throws
  {
    func choices(_ tools: ProcessRecord...) throws -> CleanupChoices {
      let session = Session.make(
        "w", root: VerdictRulesTests.opencode, harness: .openCode, title: "Import job",
        ownsRoot: false, branches: tools, engines: [VerdictRulesTests.opencode])
      let scene = VerdictRulesTests.engine(runs: 0).with {
        $0.processes += tools
        $0.sessions = [session]
      }
      return try Self.choices(scene, with: tools[0].pid)
    }
    let tool = ProcessRecord.make(201, parent: 200, path: "/bin/zsh")
    let backup = ProcessRecord.make(202, parent: 200, path: "/opt/bin/backup", user: 0)

    let both = try choices(backup, tool)
    let alone = try choices(backup)

    #expect(both.end == (try choices(tool)).end)
    #expect(both.end?.obstacle?.hasPrefix("It has no window to close.") == true)
    #expect(both.slowDown?.obstacle?.hasPrefix("Its work runs in OpenCode's") == true)
    // Then nothing of it can be ended one by one either.
    #expect(alone.end == Choice("End Session…", obstacle: "It belongs to another user."))
    #expect(alone.slowDown == Choice("Slow Down", obstacle: "It belongs to another user."))
  }

  // MARK: Several things

  /// Spotlight is like that: root runs its index, and the person whatever reads their files.
  @Test func `a person can choose as soon as one of several things may be ended`() throws {
    let indexer = ProcessRecord.make(200, path: "/usr/libexec/exampled", user: 0)
    let reader = ProcessRecord.make(201, path: "/usr/libexec/exampled")
    // It hangs below the other one, which would not take it along.
    let below = ProcessRecord.make(201, parent: 200, path: "/usr/libexec/exampled")

    for scene in [Scene(processes: [indexer, reader]), Scene(processes: [indexer, below])] {
      let choices = try Self.choices(scene)

      #expect(choices.isSeveralThings)
      #expect(choices.end == nil)
      #expect(choices.slowDown == nil)
    }
  }

  @Test func `one of several things that is slow gets its speed back beside those that stay`()
    throws
  {
    let scene = Scene(processes: [Self.example(200, user: 0), Self.example(201)]).with {
      $0.slowed = [Self.example(201).key]
    }

    let choices = try Self.choices(scene)

    #expect(choices.isSeveralThings)
    #expect(choices.slowed == [Self.example(201).key])
  }
}

/// No menu offers what would not happen, and none is grey for no reason. Many made-up Macs are
/// searched for one where that is not so. What may be ended is told by who has made them.
struct CleanupChoicesInvariantTests {
  /// How often something came up. A search that never meets it proves nothing.
  struct Tally {
    var offers = 0
    var offersBesideWhatStays = 0
    var choicesBesideWhatStays = 0
    var staying = 0
    var slowInPart = 0
    var restSlowsDown = 0
  }

  /// A group with what its row and its menu say, and what of it runs.
  struct Row {
    let group: LoadGroup
    let verdict: Verdict
    let choices: CleanupChoices
    let proposer: CleanupProposer
    let running: [RandomMac.Spec]
    let endable: Set<ProcessRecord.Key>
    /// What the rows of those that have to stay are called.
    let staying: [String]
    /// The Session it is, with a window or without one.
    let session: Session?
    let place: Comment
  }

  @Test func `a menu offers what can be done, and is grey only when nothing can`() throws {
    var tally = Tally()
    for seed in 0..<60 {
      let mac = RandomMac(seed: UInt64(seed))
      let endable = Set(
        mac.specs.filter {
          $0.user == 501 && !$0.isZombie && !$0.isNeeded && !mac.protected.contains($0.pid)
        }.map(\.key))
      var random = FixedRandom(seed: UInt64(seed))
      let slowed = Set(mac.specs.map(\.key).filter { endable.contains($0) && random.hits(20) })
      let scene = mac.scene.with { $0.slowed = slowed }
      let look = scene.look
      let profiler = GroupProfileTests.profiler(of: scene)
      for group in look.groups {
        let running = mac.specs.filter { group.processes.contains($0.key) && !$0.isZombie }
        // Of the others there are far more, and nothing about them is in doubt.
        guard running.contains(where: { !endable.contains($0.key) || slowed.contains($0.key) })
        else { continue }
        let verdict = try #require(profiler.profile(of: group, by: .cpu).verdict)
        let row = Row(
          group: group, verdict: verdict,
          choices: look.proposer.choices(for: .group(group.id), verdict: verdict),
          proposer: look.proposer, running: running,
          endable: endable.intersection(running.map(\.key)),
          staying: profiler.processes(of: group, by: .cpu)
            .filter { !endable.contains($0.id) && !$0.process.isZombie }.map(\.program.label),
          session: mac.sessions.first { group.kind == .session($0.id) },
          place: "Mac \(seed), \(group.id)")
        checkEnding(row, endable, &tally)
        checkSlowingDown(row, slowed, &tally)
      }
    }

    #expect(tally.offers > 50)
    #expect(tally.offersBesideWhatStays > 0)
    #expect(tally.choicesBesideWhatStays > 5)
    #expect(tally.staying > 50)
    #expect(tally.slowInPart > 20)
    #expect(tally.restSlowsDown > 10)
  }

  private func checkEnding(
    _ row: Row, _ endable: Set<ProcessRecord.Key>, _ tally: inout Tally
  ) {
    let proposal = row.proposer.proposal(for: .group(row.group.id))
    let isUsable = row.choices.isSeveralThings || row.choices.end?.obstacle == nil
    let hasStaying = row.endable.count < row.running.count
    if row.choices.isSeveralThings {
      #expect(!row.endable.isEmpty && proposal == nil, row.place)
      if hasStaying { tally.choicesBesideWhatStays += 1 }
    } else if isUsable {
      let signalled = (proposal?.targets.map(\.id) ?? []) + (proposal?.applications ?? [])
      #expect(!signalled.isEmpty && endable.isSuperset(of: signalled), row.place)
      tally.offers += 1
      if row.verdict.kind == .leaveIt { tally.offersBesideWhatStays += 1 }
    } else if row.session?.ownsRoot != false {
      // One without a window has none to close, whatever of it could be ended.
      #expect(
        proposal.map { endable.isDisjoint(with: $0.asked) } ?? row.endable.isEmpty, row.place)
      tally.staying += 1
    }
    // What holds for a part is not said of the whole. The row of a Session is about its window.
    if row.verdict.kind == .leaveIt, !row.endable.isEmpty, row.session?.ownsRoot != true {
      #expect(row.staying.contains { row.verdict.reason.hasPrefix($0) }, row.place)
    }
  }

  private func checkSlowingDown(
    _ row: Row, _ slowed: Set<ProcessRecord.Key>, _ tally: inout Tally
  ) {
    let slow = Set(row.running.map(\.key)).intersection(slowed)
    #expect(Set(row.choices.slowed) == slow, row.place)
    guard !slow.isEmpty, !row.choices.isSeveralThings else { return }
    #expect((row.choices.slowDown == nil) == (slow.count == row.running.count), row.place)
    guard let slowDown = row.choices.slowDown else { return }
    tally.slowInPart += 1
    let members = row.proposer.slowdown(of: .group(row.group.id))?.members ?? []
    #expect((slowDown.obstacle == nil) == !members.isEmpty, row.place)
    #expect(slowed.isDisjoint(with: members), row.place)
    if !members.isEmpty { tally.restSlowsDown += 1 }
  }
}
