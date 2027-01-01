import AAMCore
import Foundation
import Testing

/// What the dialog of a Cleanup says besides the sentences a person must read: what ends and how, and
/// what is still there afterwards.
struct CleanupDialogTests {
  typealias Scene = VerdictScene
  typealias Reports = CleanupReportTests

  /// A script that has started an application and a worker. The worker may ignore a request to exit.
  static let script = Scene(processes: [
    .make(200, path: "/opt/bin/script", footprint: 10 * Reports.megabyte),
    .make(
      210, parent: 200, path: "/Applications/Example.app/Contents/MacOS/Example",
      footprint: 90 * Reports.megabyte),
    .make(
      211, parent: 210, path: "/Applications/Example.app/Contents/Helpers/example-helper",
      footprint: 20 * Reports.megabyte),
    .make(
      220, parent: 200, path: "/opt/bin/worker", footprint: 5 * Reports.megabyte,
      ignoresPoliteRequest: true),
  ])

  func flow(for subject: CleanupSubject, in scene: Scene) -> CleanupFlow {
    CleanupFlow(subject: subject, proposal: scene.proposal(for: subject))
  }

  func flow(ending pids: Int32..., in scene: Scene) -> CleanupFlow {
    flow(
      for: .processes(scene.processes.filter { pids.contains($0.pid) }.map(\.key)), in: scene)
  }

  func proposal(ending pids: Int32..., in scene: Scene) throws -> CleanupProposal {
    let keys = scene.processes.filter { pids.contains($0.pid) }.map(\.key)
    return try #require(scene.proposal(for: .processes(keys)))
  }

  static func simulator() throws -> CleanupProposal {
    try #require(
      CleanupReportOfOthersTests.simulator.proposal(for: .group("machine:simulator")))
  }

  // MARK: Around the list

  @Test func `above the list stands how much ends`() {
    #expect(flow(ending: 200, 300, in: Reports.two).summary == "4 processes using 412 MB")
    #expect(flow(ending: 300, in: Reports.two).summary == "1 process using 67 MB")
  }

  @Test func `the button says what it does`() throws {
    #expect(try proposal(ending: 200, in: Reports.two).confirmTitle == "End 3 Processes")
    #expect(try proposal(ending: 300, in: Reports.two).confirmTitle == "End 1 Process")
    // An application takes along what it has started, and can say no.
    #expect(try proposal(ending: 210, in: Self.script).confirmTitle == "Quit")
    #expect(try proposal(ending: 200, in: Self.script).confirmTitle == "End 4 Processes")
    #expect(try Self.simulator().confirmTitle == "Shut Down")
  }

  @Test func `beside the button stands how it ends`() throws {
    #expect(
      try proposal(ending: 200, in: Reports.two).explanation
        == "Each process is asked to exit. What has not exited after 5 seconds is ended by force.")
    #expect(
      try proposal(ending: 300, in: Reports.two).explanation
        == "It is asked to exit. If it has not exited after 5 seconds, it is ended by force.")
    #expect(try proposal(ending: 210, in: Self.script).explanation == "Nothing is ended by force.")
    #expect(try Self.simulator().explanation == "Uses Xcode's own tool.")
  }

  /// What an application has started gets no request of its own.
  @Test func `applications among other things end in another way than these`() throws {
    let rest =
      " Every other process is asked to exit, and what has not exited after 5 seconds is ended by "
      + "force."
    let alone = Self.script.with { $0.processes.removeAll { $0.pid == 211 } }

    #expect(
      try proposal(ending: 200, in: Self.script).explanation
        == "Applications are asked to quit, together with what they started." + rest)
    #expect(
      try proposal(ending: 200, in: alone).explanation == "Applications are asked to quit." + rest)
  }

  @Test func `while it goes on the dialog says what is going on`() throws {
    #expect(try proposal(ending: 200, in: Self.script).progressText == "Ending…")
    #expect(try proposal(ending: 210, in: Self.script).progressText == "Quitting…")
    #expect(try Self.simulator().progressText == "Shutting down…")
  }

  // MARK: Nothing ends

  /// `Reports.two` without the button: whatever is in here has to stay.
  static func staying(_ pids: Set<Int32>) -> Scene {
    Reports.two.with { scene in
      scene.protected = pids
      scene.requests = [
        CleanupRequest(
          id: "r1", createdAt: Scene.now, requester: nil, reason: "",
          targets: scene.processes.filter { pids.contains($0.pid) }.map(\.key))
      ]
    }
  }

  @Test func `without anything to end there is no button`() throws {
    let proposal = try proposal(ending: 300, in: Self.staying([300]))

    #expect(proposal.confirmTitle == nil)
    #expect(proposal.explanation == nil)
  }

  @Test func `why one process has to stay is told once`() {
    let scene = Self.staying([300])
    let flow = flow(
      for: .process(scene.processes[3].key, withWhatItStarted: true), in: scene)

    #expect(flow.proposal?.message == "Agent Activity Monitor runs in it.")
    #expect(flow.summary == nil)
    #expect(scene.look.proposer.leftAlone(by: flow).isEmpty)
  }

  @Test func `of several each has a reason of its own`() {
    let scene = Self.staying([200, 201, 202, 300])
    let flow = flow(ending: 200, 300, in: scene)

    #expect(flow.proposal?.message == "Nothing of it can be ended.")
    #expect(flow.summary == nil)
    #expect(scene.look.proposer.leftAlone(by: flow).map(\.name) == ["server", "importer"])
  }

  /// Who has started a tool decides what it is called.
  @Test func `what has to stay is called there what the list calls it`() {
    let editor = "/Applications/Example Editor.app/Contents/"
    let scene = Self.staying([300, 501]).with {
      $0.processes += [
        .make(500, path: editor + "MacOS/Electron"),
        .make(501, parent: 500, path: editor + "Resources/bin/rg"),
      ]
    }
    let flow = flow(ending: 300, 501, in: scene)

    #expect(
      scene.look.proposer.leftAlone(by: flow).map(\.name) == ["importer", "Example Editor · rg"])
  }

  /// Its message says who asks.
  @Test func `a request nobody can carry out says so, and why`() {
    let scene = Self.staying([300])
    let flow = flow(for: .request("r1"), in: scene)

    #expect(flow.summary == "Nothing of it can be ended.")
    #expect(
      scene.look.proposer.leftAlone(by: flow).map(\.reason) == ["it must never be ended"])
  }

  /// The person has asked for the server, which has ended by itself.
  @Test func `why the rest of something has to stay is told as well`() throws {
    let scene = Self.staying([201]).with { $0.processes.removeAll { $0.pid != 201 } }
    var flow = flow(
      for: .process(Reports.two.processes[0].key, withWhatItStarted: true), in: Reports.two)
    _ = flow.start()
    flow.askAgain(about: try proposal(ending: 201, in: scene))

    #expect(flow.proposal?.message == "Nothing of it can be ended.")
    #expect(scene.look.proposer.leftAlone(by: flow).map(\.name) == ["esbuild"])
  }

  // MARK: The list

  @Test func `a row has what a process is, whose it is and what it holds`() {
    let scene = ProposalOfSessionTests.session().with {
      $0.processes.append(
        .make(201, parent: 200, path: "/opt/bin/esbuild", cwd: Scene.storefront, rss: 9))
    }
    let rows = flow(ending: 200, in: scene).rows

    #expect(rows.map(\.id.pid) == [200, 201])
    #expect(rows.map(\.name) == ["dev.mjs", "esbuild"])
    // That nobody knows what it is says nothing.
    #expect(rows.map(\.place) == ["Dev server · Checkout redesign", "Checkout redesign"])
    #expect(rows.map(\.memoryBytes) == [0, 9])
    #expect(rows.allSatisfy { $0.manner == nil && !$0.isNew })
  }

  @Test func `a Session the title is about is not named again in every row`() {
    let scene = ProposalOfSessionTests.session()
    let rows = flow(for: .session(scene.id("a")), in: scene).rows

    #expect(rows.map(\.name) == ["worker", "Claude Code", "dev.mjs"])
    #expect(rows.map(\.place) == [nil, "Harness", "Dev server"])
  }

  @Test func `a row leaves out what nobody knows`() {
    let rows = flow(ending: 200, in: ProposalOfProcessTests.tree).rows

    #expect(rows.map(\.name) == ["vite", "esbuild", "worker"])
    #expect(rows.map(\.place) == ["Dev server", nil, nil])
  }

  @Test func `whoever ends in another way than the others is told apart`() {
    let rows = flow(ending: 200, in: Self.script).rows

    #expect(rows.map(\.id.pid) == [200, 210, 220, 211])
    #expect(
      rows.map(\.manner) == [
        nil, "asked to quit", "may ignore the request", "ends with its application",
      ])
  }

  /// Nobody asks what runs in a simulator that is shut down around it.
  @Test func `in a simulator everybody ends in the same way`() {
    let scene = CleanupReportOfOthersTests.simulator.with {
      $0.processes[1] = .make(
        501, parent: 500, path: "/opt/runtime/Example.app/Contents/MacOS/Example",
        ignoresPoliteRequest: true)
    }
    let rows = flow(for: .group("machine:simulator"), in: scene).rows

    #expect(rows.map(\.id.pid) == [500, 501])
    #expect(rows.allSatisfy { $0.manner == nil })
  }

  // MARK: Reopening Sessions

  @Test func `a command needs no title when the question is about its Session alone`() throws {
    let scene = Scene.session(.idle, active: 30)
    let finding = CleanupSubject.findings(scene.findings.map(FindingReference.init))

    for subject in [.session(scene.id("a")), finding] {
      let proposal = try #require(scene.proposal(for: subject))
      #expect(proposal.title.contains("\"Checkout redesign\""))
      #expect(proposal.resume.map(\.title) == ["Checkout redesign"])
      #expect(!proposal.resumeNeedsTitles)
    }
  }

  @Test func `otherwise it is said which Session a command reopens`() throws {
    typealias Windows = ProposalOfSessionTests
    let both = Windows.window("Fix the login")
    let unknown = Windows.window("Fix the login", knows: false)
    let process = try #require(Scene.session(.idle, active: 30).proposal(ending: 100))
    let two = try #require(both.proposal(for: .session(both.id("a"))))
    let other = try #require(unknown.proposal(for: .session(unknown.id("pid-100"))))

    #expect(process.title == "End \"Claude Code\"?")
    #expect(process.resume.map(\.title) == ["Checkout redesign"])
    #expect(two.title == "End the Session \"Checkout redesign\"?")
    #expect(two.resume.map(\.title) == ["Checkout redesign", "Fix the login"])
    #expect(other.title == "End the Session \"OpenCode window\"?")
    #expect(other.resume.map(\.title) == ["Fix the login"])
    #expect([process, two, other].allSatisfy { $0.resumeNeedsTitles })
  }

  // MARK: What is still there afterwards

  /// The sentence about them names two.
  @Test func `everything a Session leaves in the shared service is listed`() throws {
    let scene = ProposalOfSessionTests.connected()
    let proposal = try #require(scene.proposal(for: .session(scene.id("a"))))

    let goingOn = scene.look.proposer.goingOn(after: proposal)

    #expect(goingOn.title == "4 processes keep running")
    #expect(goingOn.rows.map(\.name) == ["zsh", "vite", "vitest", "worker"])
    #expect(goingOn.rows.map(\.id.pid) == [220, 221, 222, 300])
    #expect(goingOn.rows.map(\.memoryBytes) == [1000, 1000, 1000, 1000])
  }

  @Test func `one that goes on is not called several, and without any there is no list`() throws {
    let one = ProposalOfSessionTests.connected().with { scene in
      scene.processes.removeAll { [220, 221, 222].contains($0.pid) }
    }
    let proposal = try #require(one.proposal(for: .session(one.id("a"))))

    #expect(one.look.proposer.goingOn(after: proposal).title == "1 process keeps running")
    #expect(
      Reports.two.look.proposer.goingOn(after: try self.proposal(ending: 300, in: Reports.two))
        .rows.isEmpty)
  }

  @Test func `what is left alone is told by its name, with the reason`() {
    let root = ProcessRecord.make(400, path: "/opt/bin/backup", user: 0)
    let ended = ProcessRecord.make(410, path: "/opt/bin/build", zombie: true)
    let scene = Reports.two.with { $0.processes += [root, ended] }
    let gone = ProcessRecord.Key(pid: 999, startedAt: epoch)
    let flow = flow(
      for: .processes([scene.processes[3].key, root.key, ended.key, gone]), in: scene)

    let left = scene.look.proposer.leftAlone(by: flow)

    #expect(flow.canConfirm)
    #expect(left.map(\.id.pid) == [400, 410, 999])
    #expect(left.map(\.name) == ["backup", "build", nil])
    #expect(
      left.map(\.reason) == [
        "it does not belong to you",
        "it has ended already and waits to be collected by its parent",
        "there is no such process any more",
      ])
  }
}
