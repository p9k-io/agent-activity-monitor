import AAMCore
import Foundation
import Testing

/// What the menu of something on show offers, and why it does not offer the rest.
struct CleanupChoicesTests {
  typealias Scene = VerdictScene
  typealias Choice = CleanupChoices.Choice

  static let leaveIt = Verdict(.leaveIt, "It belongs to macOS, not to you.")

  /// The choices for the group a process is in, with the Verdict that is on show there.
  static func choices(
    _ scene: Scene, with pid: Int32 = 200, cannotRemember: String? = nil
  ) throws -> CleanupChoices {
    let look = scene.look
    let group = try #require(look.groups.first { $0.processes.contains { $0.pid == pid } })
    let verdict = GroupProfileTests.profiler(of: scene).profile(of: group, by: .cpu).verdict
    return look.proposer.choices(
      for: .group(group.id), verdict: verdict, cannotRemember: cannotRemember)
  }

  static func example(
    _ pid: Int32 = 200, parent: Int32 = 1, user: UInt32 = 501, zombie: Bool = false
  ) -> ProcessRecord {
    .make(pid, parent: parent, path: "/opt/bin/example", user: user, zombie: zombie)
  }

  // MARK: What it is called

  @Test func `a Session ends as a Session, and slows down with everything below its window`()
    throws
  {
    let choices = try Self.choices(SlowdownProposalTests.building, with: 100)

    #expect(choices.end == Choice("End Session…"))
    #expect(choices.slowDown == Choice("Slow Down"))
    #expect(choices.slowed.isEmpty)
    #expect(choices.shown == Scene.window.key)
  }

  @Test func `an application is asked to quit`() throws {
    let scene = Scene(processes: [ProposalOfGroupTests.helper, Scene.browser])

    let choices = try Self.choices(scene, with: 70)

    #expect(choices.end == Choice("Quit…"))
    #expect(choices.slowDown == Choice("Slow Down"))
    #expect(choices.shown == Scene.browser.key)
  }

  @Test func `anything else ends`() throws {
    let program = try Self.choices(ProposalOfProcessTests.tree)
    let engine = try Self.choices(ProposalOfEngineTests.service(.working))
    let pages = try Self.choices(GroupProfileTests.browserPages)

    for choices in [program, engine, pages] {
      #expect(choices.end == Choice("End…"))
      #expect(choices.slowDown == Choice("Slow Down"))
      #expect(choices.shown?.pid == 200)
    }
  }

  /// What would end is what decides, and not what the group is called.
  @Test func `a virtual machine ends with its application, or by itself`() throws {
    let docker = try Self.choices(ProposalOfMachineTests.docker)
    let colima = try Self.choices(ProposalOfMachineTests.colima)

    #expect(docker.end == Choice("Quit…"))
    // Quitting the application ends the machine. It is the machine that a person wants to see.
    #expect(docker.shown == ProposalOfMachineTests.machine.key)
    #expect(colima.end == Choice("End…"))
  }

  /// Some applications run theirs as root. Nobody but the application can do anything with it.
  @Test func `the machine is there to see as well when it belongs to another user`() throws {
    let scene = ProposalOfMachineTests.docker.with {
      $0.processes = $0.processes.map { $0.pid == 200 ? $0.with(user: 0) : $0 }
    }

    let choices = try Self.choices(scene)

    #expect(choices.shown?.pid == 200)
  }

  /// The application is asked to quit, and the program that has started it gets a signal.
  @Test func `a program does not quit because it has started an application`() {
    let scene = Scene(processes: [Self.example(), Scene.browser.with(parent: 200)])

    let choices = look(scene).choices(
      for: .process(Self.example().key, withWhatItStarted: true))

    #expect(scene.proposal(ending: 200)?.applications == [Scene.browser.key])
    #expect(choices.end == Choice("End…"))
  }

  static func simulator(_ device: String?) -> Scene {
    Scene(processes: [VerdictRulesTests.simulator]).with {
      $0.inducedLoad = [
        BelongingTests.load(
          .simulator(device: device), of: "Simulator", VerdictRulesTests.simulator)
      ]
    }
  }

  @Test func `a simulator is shut down, when it is known which one it is`() throws {
    let known = try Self.choices(Self.simulator("X"))
    let unknown = try Self.choices(Self.simulator(nil))

    #expect(known.end == Choice("Shut Down…"))
    #expect(
      unknown.end == Choice("Shut Down…", obstacle: "Which simulator it is cannot be told."))
    #expect(unknown.slowDown == Choice("Slow Down"))
  }

  // MARK: Several things

  @Test func `of several things that only share a name a person has to choose`() throws {
    let choices = try Self.choices(Scene(processes: [Self.example(200), Self.example(201)]))

    #expect(choices.isSeveralThings)
    #expect(choices.end == nil)
    #expect(choices.slowDown == nil)
    #expect(try !Self.choices(Scene(processes: [Self.example()])).isSeveralThings)
  }

  @Test func `the one of them that holds the most memory is what there is to see`() throws {
    let scene = Scene(
      processes: [201, 202, 203].map { pid in
        .make(pid, path: "/opt/bin/example", footprint: pid == 202 ? 900 : 100)
      })

    #expect(try Self.choices(scene, with: 201).shown?.pid == 202)
  }

  @Test func `there is nothing to see of what has ended`() {
    let gone = Self.example(200)
    let proposer = look(Scene(processes: [Self.example(201)]))
    // macOS gives a number to somebody else when nobody has it any more.
    let successor = ProcessRecord.make(200, path: "/opt/bin/other", startedAfter: 60)

    for proposer in [proposer, look(Scene(processes: [successor]))] {
      #expect(proposer.choices(for: .process(gone.key, withWhatItStarted: true)).shown == nil)
      #expect(proposer.choices(for: .group("none")).shown == nil)
    }
  }

  @Test func `one of them that is slowed down can get its speed back from here`() throws {
    let scene = Scene(processes: [Self.example(200), Self.example(201)]).with {
      $0.slowed = [Self.example(201).key]
    }

    #expect(try Self.choices(scene).isSeveralThings)
    #expect(try Self.choices(scene).slowed == [Self.example(201).key])
  }

  // MARK: What is not possible

  @Test func `what has to stay says why, in the words of its Verdict`() throws {
    let scene = Scene(processes: [
      .make(200, path: "/usr/libexec/exampled", user: 0),
      .make(201, path: "/usr/libexec/exampled", user: 0),
    ])

    let choices = try Self.choices(scene)

    // It is several things as well. But choosing among them would lead nowhere.
    #expect(!choices.isSeveralThings)
    #expect(choices.end == Choice("End…", obstacle: Self.leaveIt.reason))
    #expect(choices.slowDown == Choice("Slow Down", obstacle: Self.leaveIt.reason))
  }

  @Test func `an application that has to stay cannot be asked to quit`() throws {
    let app = ProcessRecord.make(200, path: VerdictRulesTests.app)
    let choices = try Self.choices(Scene(processes: [app]).with { $0.protected = [200] })

    let itself = "This is Agent Activity Monitor itself."
    #expect(choices.end == Choice("Quit…", obstacle: itself))
    #expect(choices.slowDown == Choice("Slow Down", obstacle: itself))
  }

  @Test func `a Session without a window says why it can be neither ended nor slowed down`() throws
  {
    let tool = ProcessRecord.make(201, parent: 200, path: "/bin/zsh")
    let session = Session.make(
      "w", root: VerdictRulesTests.opencode, harness: .openCode, title: "Import job",
      ownsRoot: false, branches: [tool], engines: [VerdictRulesTests.opencode])
    let scene = VerdictRulesTests.engine(runs: 0, tool).with { $0.sessions = [session] }

    let choices = try Self.choices(scene, with: 201)

    #expect(
      choices.end
        == Choice(
          "End Session…",
          obstacle: "It has no window to close. Its processes can be ended one by one."))
    #expect(
      choices.slowDown
        == Choice(
          "Slow Down",
          obstacle: "Its work runs in OpenCode's own server. "
            + "Slow down its processes one by one."))
    #expect(!choices.isSeveralThings)
    #expect(choices == look(scene).choices(for: .session(session.id)))
  }

  private func look(_ scene: Scene) -> CleanupProposer { scene.look.proposer }

  @Test func `a window of the shared service can be closed, and its work not slowed down`() throws {
    let choices = try Self.choices(SlowdownProposalTests.served)

    #expect(choices.end == Choice("End Session…"))
    #expect(choices.slowDown?.obstacle?.hasPrefix("Its work runs in OpenCode's") == true)
  }

  @Test func `without its data the app slows nothing down, and still ends everything`() throws {
    let choices = try Self.choices(
      SlowdownProposalTests.building, with: 100, cannotRemember: Slowdown.needsData)

    #expect(choices.end == Choice("End Session…"))
    #expect(choices.slowDown == Choice("Slow Down", obstacle: Slowdown.needsData))
  }

  @Test func `what has ended meanwhile says so`() {
    let gone = Self.example(200)
    let ended = "It has ended already."
    let proposer = look(Scene(processes: [Self.example(201)]))

    for subject in [
      CleanupSubject.process(gone.key, withWhatItStarted: true), .group("machine:name:gone"),
    ] {
      let choices = proposer.choices(for: subject)
      #expect(choices.end == Choice("End…", obstacle: ended))
      #expect(choices.slowDown == Choice("Slow Down", obstacle: ended))
      #expect(!choices.isSeveralThings)
    }
  }

  @Test func `a program of which nothing is left but to collect it is not several things`() throws {
    let scene = Scene(processes: [
      .make(300, path: "/opt/bin/other"), Self.example(200, parent: 300, zombie: true),
    ])

    let choices = try Self.choices(scene)

    let reason = "It has ended already and waits for other to collect it."
    #expect(choices.end == Choice("End…", obstacle: reason))
    #expect(!choices.isSeveralThings)
    #expect(choices.shown?.pid == 200)
  }

  @Test func `nobody has to choose among things that have ended`() throws {
    let look = Scene(processes: [
      .make(300, path: "/opt/bin/other"), Self.example(200, parent: 300, zombie: true),
      Self.example(201, parent: 300, zombie: true),
    ]).look
    let group = try #require(look.groups.first { $0.processes.contains { $0.pid == 200 } })

    let choices = look.proposer.choices(for: .group(group.id))

    #expect(choices.end == Choice("End…", obstacle: "It has ended already."))
    #expect(!choices.isSeveralThings)
  }

  // MARK: One process

  @Test func `one process has the same choices, without a Verdict as well`() {
    let scene = SlowdownProposalTests.building
    let foreign = Self.example(300, user: 502)
    let proposer = look(scene.with { $0.processes.append(foreign) })
    let script = SlowdownProposalTests.script.key

    let tree = proposer.choices(for: .process(script, withWhatItStarted: true))
    let alone = proposer.choices(for: .process(script, withWhatItStarted: false))
    let other = proposer.choices(for: .process(foreign.key, withWhatItStarted: true))

    #expect(tree.end == Choice("End…"))
    #expect(tree.slowDown == Choice("Slow Down"))
    #expect(tree.shown == script)
    #expect(alone.end == Choice("End…"))
    // Whatever it starts from then on would be slow as well.
    #expect(alone.slowDown == nil)
    // In the words of the Verdict that somebody else would have on show.
    #expect(other.end == Choice("End…", obstacle: "It belongs to another user."))
    #expect(other.slowDown == Choice("Slow Down", obstacle: "It belongs to another user."))
  }

  // MARK: What is slow

  @Test func `a part that is slow gets its speed back, and the rest can be slowed down too`() throws
  {
    let worker = SlowdownProposalTests.worker.key
    let scene = SlowdownProposalTests.building.with { $0.slowed = [worker] }
    let session = try Self.choices(scene, with: 100)
    let proposer = look(scene)

    #expect(session.slowed == [worker])
    #expect(session.slowDown == Choice("Slow Down"))
    #expect(session.end == Choice("End Session…"))
    #expect(proposer.choices(for: .session(scene.id("a"))).slowed == [worker])
    #expect(proposer.choices(for: .session(scene.id("a"))).slowDown == Choice("Slow Down"))
    #expect(
      proposer.slowdown(of: .session(scene.id("a")))?.members
        == [Scene.window.key, SlowdownProposalTests.script.key])
  }

  /// A process is slow or it is not, whatever runs below it.
  @Test func `a process that is slow gets its speed back, and one that is not can be slowed down`()
  {
    let worker = SlowdownProposalTests.worker.key
    let proposer = look(SlowdownProposalTests.building.with { $0.slowed = [worker] })

    let slow = proposer.choices(for: .process(worker, withWhatItStarted: true))
    let script = proposer.choices(
      for: .process(SlowdownProposalTests.script.key, withWhatItStarted: true))

    #expect(slow.slowed == [worker])
    #expect(slow.slowDown == nil)
    #expect(script.slowed.isEmpty)
    #expect(script.slowDown == Choice("Slow Down"))
  }

  @Test func `when everything that runs is slow, nothing is left to slow down`() throws {
    let all = [
      Scene.window.key, SlowdownProposalTests.script.key, SlowdownProposalTests.worker.key,
    ]
    let scene = SlowdownProposalTests.building.with {
      $0.slowed = Set(all)
      $0.processes.append(.make(112, parent: 110, path: "/opt/bin/worker", zombie: true))
    }

    let choices = try Self.choices(scene, with: 100)

    #expect(Set(choices.slowed) == Set(all))
    #expect(choices.slowDown == nil)
  }

  @Test func `a part that is slow says why the rest cannot be slowed down`() throws {
    let served = try Self.choices(
      SlowdownProposalTests.served.with { $0.slowed = [SlowdownProposalTests.tool.key] })
    let unwritten = try Self.choices(
      SlowdownProposalTests.building.with { $0.slowed = [SlowdownProposalTests.worker.key] },
      with: 100, cannotRemember: Slowdown.needsData)

    #expect(served.slowed == [SlowdownProposalTests.tool.key])
    #expect(served.slowDown?.obstacle?.hasPrefix("Its work runs in OpenCode's") == true)
    #expect(unwritten.slowed == [SlowdownProposalTests.worker.key])
    #expect(unwritten.slowDown == Choice("Slow Down", obstacle: Slowdown.needsData))
  }

  /// macOS starts some parts of an application, so they do not hang below its main process.
  @Test func `parts that do not hang below a slow process have to be slowed down by themselves`()
    throws
  {
    let part = ProcessRecord.make(
      73, path: "/Applications/Example Browser.app/Contents/XPCServices/Sync")
    let scene = Scene(processes: [Scene.browser, ProposalOfGroupTests.helper, part]).with {
      $0.slowed = [Scene.browser.key, ProposalOfGroupTests.helper.key]
    }

    let choices = try Self.choices(scene, with: 73)

    #expect(choices.slowed == [Scene.browser.key, ProposalOfGroupTests.helper.key])
    #expect(
      choices.slowDown
        == Choice(
          "Slow Down",
          obstacle: "Its main process is slowed down already. Slow down the others one by one."))
  }

  /// Ending the Session is possible, so its Verdict has no words for that.
  @Test func `a rest that has to stay cannot be slowed down either`() throws {
    let backup = ProcessRecord.make(112, parent: 110, path: "/opt/bin/backup", user: 0)
    let scene = SlowdownProposalTests.building.with {
      $0.slowed = Set($0.processes.map(\.key))
      $0.processes.append(backup)
    }

    let choices = try Self.choices(scene, with: 100)

    #expect(choices.end == Choice("End Session…"))
    #expect(
      choices.slowDown
        == Choice("Slow Down", obstacle: "Nothing else of it can be slowed down."))
  }

  /// Nobody may be left slow because something else has changed since.
  @Test func `what has to stay by now, or cannot be written down, gets its speed back as well`()
    throws
  {
    // The app has been started from it since.
    let scene = Scene(processes: [Self.example(200)]).with {
      $0.slowed = [Self.example(200).key]
      $0.protected = [200]
    }

    let choices = try Self.choices(scene, cannotRemember: Slowdown.needsData)

    #expect(choices.end?.obstacle != nil)
    #expect(choices.slowed == [Self.example(200).key])
    #expect(choices.slowDown == nil)
  }

  // MARK: Words in a menu

  /// A menu is as wide as its longest line.
  @Test func `a long reason is told in short lines, and no word is cut`() {
    func lines(_ obstacle: String?) -> [String] {
      CleanupChoices.Choice("End…", obstacle: obstacle).obstacleLines
    }

    #expect(lines(nil).isEmpty)
    #expect(lines("It belongs to macOS, not to you.") == ["It belongs to macOS, not to you."])
    #expect(
      lines(
        "It is open in the OpenCode app, together with other conversations. Its processes can be "
          + "ended one by one.")
        == [
          "It is open in the OpenCode app, together with",
          "other conversations. Its processes can be ended",
          "one by one.",
        ])
    // A name of somebody's own can be longer than a line.
    let name = String(repeating: "x", count: 60)
    #expect(lines("It is \(name) now.") == ["It is", name, "now."])
  }
}
