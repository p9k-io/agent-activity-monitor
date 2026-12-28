import AAMCore
import Foundation
import Testing

struct CleanupProposerTests {
  let alpha = Project(root: "/work/alpha")
  let root = ProcessRecord.make(100, path: "/opt/bin/claude", rss: 300, terminal: true)
  let server = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node", rss: 200)
  let worker = ProcessRecord.make(102, parent: 101, path: "/opt/bin/esbuild", rss: 100)
  let bystander = ProcessRecord.make(900, path: "/usr/libexec/other", rss: 50)

  func session(
    _ state: SessionState = .idle, title: String? = "fix the build", resume: String? = nil
  ) -> Session {
    Session.make(
      "s1", root: root, title: title, state: state,
      lastActivity: epoch.addingTimeInterval(-7200), resume: resume)
  }

  /// Nothing has worked for three hours, and nobody is connected with anybody.
  func proposer(
    _ processes: [ProcessRecord], sessions: [Session] = [], protected: Set<Int32> = [],
    findings: [StaleFinding] = [], groups: [LoadGroup] = [], requests: [CleanupRequest] = []
  ) -> CleanupProposer {
    var memory = Memory.empty
    for process in processes {
      memory.activity[process.key] = Memory.Activity(
        lastBusyAt: epoch.addingTimeInterval(-3 * 3600), isExact: true)
    }
    return CleanupProposer(
      reading: .of(processes, sessions: sessions),
      planner: CleanupPlanner(ownUser: 501, protected: protected), memory: memory,
      findings: findings, groups: groups, requests: requests,
      facts: MachineFacts(sockets: SocketTable(), keepAwake: [], mayRunMachines: []))
  }

  /// What is proposed for these findings together.
  func cleaningUp(
    _ findings: [StaleFinding], among processes: [ProcessRecord], sessions: [Session] = []
  ) -> CleanupProposal? {
    proposer(processes, sessions: sessions, findings: findings)
      .proposal(for: .findings(findings.map(FindingReference.init)))
  }

  /// What a person has to know when something ends that this Session has started.
  static let mayContinue = Caution(
    key: "mayContinue:claude-code:s1",
    text: "The Session \"fix the build\" started it and may go on working when it ends.")

  func ending(_ group: LoadGroup, among processes: [ProcessRecord]) -> CleanupProposal? {
    proposer(processes, groups: [group]).proposal(for: .group(group.id))
  }

  func finding(
    _ kind: StaleFinding.Kind, _ reason: StaleFinding.Reason, title: String = "node",
    session: SessionID? = nil, _ processes: [ProcessRecord], canCleanUp: Bool = true
  ) -> StaleFinding {
    StaleFinding(
      kind: kind, reason: reason, title: title, project: alpha, session: session,
      processes: processes.map(\.key), memoryBytes: 0, canCleanUp: canCleanUp)
  }

  // MARK: Ending a Session

  @Test func `ending a Session ends everything attributed to it and nothing else`() throws {
    let proposal = try #require(
      proposer([root, server, worker, bystander], sessions: [session()])
        .proposal(for: .session(session().id)))

    #expect(proposal.title == "End the Session \"fix the build\"?")
    #expect(proposal.message == "Claude Code in alpha. Last active 2h 0m ago.")
    #expect(proposal.means == .endProcesses)
    #expect(proposal.targets.map(\.process.pid) == [100, 101, 102])
    #expect(proposal.targets.map(\.kind) == [.harness, .other, .other])
    // The root of a Session is called by its Harness, not by the name of its file.
    #expect(proposal.targets.map(\.name) == ["Claude Code", "node", "esbuild"])
    #expect(proposal.targets.allSatisfy { $0.session?.id == session().id })
    #expect(proposal.memoryBytes == 600)
    #expect(proposal.cautions.isEmpty)
    #expect(proposal.canProceed)
  }

  @Test func `a proposal's memory is what its processes hold together, not their resident pages`()
    throws
  {
    let root = ProcessRecord.make(
      100, path: "/opt/bin/claude", rss: 900, footprint: 350, terminal: true)
    let server = ProcessRecord.make(
      101, parent: 100, path: "/opt/bin/node", rss: 600, footprint: 120)
    // Where no footprint is known, the resident memory is what counts.
    let worker = ProcessRecord.make(102, parent: 101, path: "/opt/bin/esbuild", rss: 30)

    let proposal = try #require(
      proposer([root, server, worker], sessions: [session()])
        .proposal(for: .session(session().id)))

    #expect(proposal.memoryBytes == 500)
  }

  @Test func `a Session without a title is called by its Project`() throws {
    let untitled = session(title: nil)

    let proposal = try #require(
      proposer([root], sessions: [untitled]).proposal(for: .session(untitled.id)))

    #expect(proposal.title == "End the Session \"alpha\"?")
  }

  @Test func `ending a Session offers the command that reopens it`() throws {
    let resumable = session(resume: "claude --resume s1")

    let proposal = try #require(
      proposer([root], sessions: [resumable]).proposal(for: .session(resumable.id)))

    #expect(
      proposal.resume == [
        CleanupProposal.Resume(
          session: resumable.id, title: "fix the build", command: "claude --resume s1")
      ])
  }

  @Test(arguments: [
    (
      SessionState.working,
      "The Session \"fix the build\" is working right now. Ending it stops that work in the middle."
    ),
    (.waiting, "The Session \"fix the build\" is waiting for your answer."),
    (.background, "Work the Session \"fix the build\" started is still running in the background."),
    (.unknown, "What the Session \"fix the build\" is doing cannot be told from outside."),
  ])
  func `a Session that is not idle comes with a caution`(state: SessionState, caution: String)
    throws
  {
    let busy = session(state)

    let proposal = try #require(
      proposer([root], sessions: [busy]).proposal(for: .session(busy.id)))

    #expect(proposal.cautions.map(\.text) == [caution])
  }

  @Test func `a working Session is not described by when it was last active`() throws {
    let busy = session(.working)

    let proposal = try #require(
      proposer([root], sessions: [busy]).proposal(for: .session(busy.id)))

    #expect(proposal.message == "Claude Code in alpha.")
  }

  @Test func `there is nothing to propose for a Session that is not there`() {
    #expect(proposer([bystander]).proposal(for: .session(session().id)) == nil)
  }

  @Test func `what must not be ended is listed as left alone`() throws {
    let foreign = ProcessRecord.make(101, parent: 100, path: "/opt/bin/sudo", user: 0)
    let proposal = try #require(
      proposer([root, foreign, worker], sessions: [session()])
        .proposal(for: .session(session().id)))

    #expect(proposal.refused == [CleanupPlan.Refusal(process: foreign.key, reason: .notYours)])
    #expect(proposal.targets.map(\.process.pid) == [100, 102])
  }

  // MARK: Cleaning up findings

  @Test func `one finding is proposed by its name and the reason it is Stale`() throws {
    let idle = finding(
      .idleDevServer, .serverIdle(since: epoch.addingTimeInterval(-3 * 3600)),
      session: session().id, [server])

    let proposal = try #require(
      cleaningUp([idle], among: [root, server, worker], sessions: [session()]))

    #expect(proposal.title == "Clean up \"node\"?")
    #expect(proposal.message == "Idle dev server in alpha: no CPU use for 3h 0m.")
    #expect(proposal.asked == [server.key])
    #expect(proposal.targets.map(\.process.pid) == [101, 102])
    #expect(proposal.resume.isEmpty)
  }

  @Test func `several findings are proposed together`() throws {
    let beta = ProcessRecord.make(500, path: "/opt/bin/vite", cwd: "/work/beta")
    let first = finding(.idleDevServer, .serverIdle(since: epoch), session: session().id, [server])
    let second = StaleFinding(
      kind: .ownerlessLeftover, reason: .orphan(formerSession: nil, since: nil),
      title: "Left behind in beta", project: Project(root: "/work/beta"), session: nil,
      processes: [beta.key], memoryBytes: 0)

    let proposal = try #require(
      cleaningUp([first, second], among: [root, server, worker, beta], sessions: [session()]))

    #expect(proposal.title == "Clean up 2 findings?")
    #expect(proposal.message == "In 2 Projects.")
    #expect(proposal.targets.map(\.process.pid) == [500, 101, 102])
  }

  @Test func `a finding that belongs to no Project does not name one`() throws {
    func helper(_ pid: Int32) -> (ProcessRecord, StaleFinding) {
      let process = ProcessRecord.make(pid, path: "/opt/bin/adb")
      return (
        process,
        StaleFinding(
          kind: .idleHelper,
          reason: .helperIdle(
            since: epoch.addingTimeInterval(-7500), startsAgain: "the next adb command starts it"),
          title: "adb server", project: nil, session: nil, processes: [process.key],
          memoryBytes: 0)
      )
    }
    let (one, first) = helper(600)
    let (other, second) = helper(601)
    let inProject = finding(.idleDevServer, .serverIdle(since: epoch), [server])
    func message(_ findings: StaleFinding...) -> String? {
      cleaningUp(findings, among: [root, server, one, other], sessions: [session()])?.message
    }

    #expect(message(first) == "Idle helper: no work for 2h 5m, the next adb command starts it.")
    #expect(message(first, second) == "They belong to no Project.")
    #expect(message(first, inProject) == "In 1 Project.")
  }

  @Test func `ending a virtual machine is said to end everything in it`() throws {
    let machine = ProcessRecord.make(
      710, path: "/opt/bin/com.apple.Virtualization.VirtualMachine", cwd: "/work/alpha")
    let forgotten = finding(
      .forgottenInducedLoad, .projectQuiet(since: epoch), title: machine.name, [machine])

    let proposal = try #require(
      cleaningUp([forgotten], among: [root, machine], sessions: [session()]))

    #expect(
      proposal.cautions == [
        Caution(
          key: "containers",
          text: "Everything that runs in the virtual machine stops at once, as in a power cut.")
      ])
  }

  @Test func `what runs a container or a virtual machine is never cleaned up along with others`() {
    let zombie = ProcessRecord.make(105, parent: 100, path: "node", zombie: true)
    let machine = ProcessRecord.make(710, path: "/opt/bin/vfkit", cwd: "/work/alpha")
    let command = ProcessRecord.make(720, path: "/opt/bin/docker", cwd: "/work/alpha")
    let script = ProcessRecord.make(730, path: "/opt/bin/up", cwd: "/work/alpha")
    let started = ProcessRecord.make(731, parent: 730, path: "/opt/bin/podman", cwd: "/work/alpha")
    let helper = ProcessRecord.make(740, path: "/opt/bin/adb")
    let inHelper = ProcessRecord.make(741, parent: 740, path: "/opt/bin/docker")
    let app = ProcessRecord.make(
      750, path: "/work/alpha/Example.app/Contents/MacOS/Example", cwd: "/work/alpha")
    let inApp = ProcessRecord.make(751, parent: 750, path: "/opt/bin/docker", cwd: "/work/alpha")
    let left = StaleFinding.Reason.orphan(formerSession: nil, since: epoch)
    let idle = finding(.idleDevServer, .serverIdle(since: epoch), [server])
    let findings = [
      finding(.ownerlessLeftover, .zombie(parent: 100), [zombie], canCleanUp: false),
      finding(.forgottenInducedLoad, .projectQuiet(since: epoch), [machine]),
      finding(.ownerlessLeftover, left, [command]),
      // What it has started ends with it, whether the finding names that or not.
      finding(.ownerlessLeftover, left, [script]),
      finding(.ownerlessLeftover, left, [app]),
      // These two belong to no Project.
      finding(.idleHelper, .helperIdle(since: epoch, startsAgain: "it starts again"), [helper]),
      idle,
    ]

    let proposer = proposer(
      [
        root, server, worker, zombie, machine, command, script, started, helper, inHelper, app,
        inApp,
      ], sessions: [session()])

    #expect(proposer.cleanableTogether(findings) == [idle])
  }

  @Test func `a finding that cannot be cleaned up is left out`() throws {
    let zombie = ProcessRecord.make(105, parent: 100, path: "node", zombie: true)
    let stuck = finding(.ownerlessLeftover, .zombie(parent: 100), [zombie], canCleanUp: false)
    let idle = finding(.idleDevServer, .serverIdle(since: epoch), [server])
    let processes = [root, server, zombie]

    #expect(cleaningUp([stuck], among: processes, sessions: [session()]) == nil)
    let proposal = try #require(
      cleaningUp([stuck, idle], among: processes, sessions: [session()]))
    #expect(proposal.title == "Clean up \"node\"?")
    #expect(proposal.asked == [server.key])
  }

  @Test func `an Idle session among the findings is ended like any Session`() throws {
    let waiting = session(.waiting, resume: "claude --resume s1")
    let idle = finding(
      .idleSession, .sessionIdle(since: epoch.addingTimeInterval(-90_000)),
      title: "fix the build", session: waiting.id, [root, server, worker])

    let proposal = try #require(
      cleaningUp([idle], among: [root, server, worker], sessions: [waiting]))

    #expect(proposal.message == "Idle session in alpha: no activity for 1d 1h.")
    #expect(
      proposal.cautions.map(\.text) == [
        "The Session \"fix the build\" is waiting for your answer."
      ])
    #expect(proposal.resume.map(\.command) == ["claude --resume s1"])
  }

  @Test func `an older copy of a server is only probably left behind, and the proposal says so`()
    throws
  {
    let older = finding(
      .ownerlessLeftover, .olderDuplicate(of: 150), session: session().id, [server])

    let proposal = try #require(
      cleaningUp([older], among: [root, server], sessions: [session(.working)]))

    #expect(
      proposal.cautions == [
        Caution(
          key: "duplicate:150",
          text: "A newer copy of \"node\" runs in the same Session, so the older one is probably "
            + "left behind. If the Session still uses it, what it offers stops working there."),
        Self.mayContinue,
      ])
  }

  @Test func `the same sentence is shown once, however many findings it is about`() throws {
    let other = ProcessRecord.make(103, parent: 100, path: "/opt/bin/node")
    let first = finding(
      .ownerlessLeftover, .olderDuplicate(of: 150), session: session().id, [server])
    let second = finding(
      .ownerlessLeftover, .olderDuplicate(of: 151), session: session().id, [other])

    let proposal = try #require(
      cleaningUp([first, second], among: [root, server, other], sessions: [session()]))

    // Each of them has a key of its own, so that the end of one does not make the other new.
    #expect(
      proposal.cautions.map(\.key) == [
        "duplicate:150", "duplicate:151", "mayContinue:claude-code:s1",
      ])
    #expect(proposal.sentences.count == 2)
  }

  // MARK: Culprits

  @Test func `the web content of an application can be ended`() throws {
    let helper = ProcessRecord.make(700, path: "/System/WebKit/com.apple.WebKit.WebContent")
    let culprit = LoadGroup(
      id: "machine:web-content:com.example.app", title: "Web content of Example",
      kind: .pages(application: "com.example.app"), project: nil, cpuPercent: 120, memoryBytes: 0,
      processes: [helper.key])

    let proposal = try #require(ending(culprit, among: [helper, bystander]))

    #expect(culprit.cleanupCommand == "End…")
    #expect(proposal.title == "End \"Web content of Example\"?")
    #expect(proposal.means == .endProcesses)
    #expect(proposal.targets.map(\.process.pid) == [700])
    #expect(proposal.targets.first?.kind == nil)
    #expect(
      proposal.cautions == [
        Caution(
          key: "pages",
          text: "The pages go blank or load again, depending on the application. "
            + "What was typed into a page and not saved is lost.")
      ])
  }

  @Test func `a simulator is shut down by its device, not by ending its processes`() throws {
    let device = "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"
    let launchd = ProcessRecord.make(800, path: "/Library/CoreSimulator/launchd_sim")
    let culprit = LoadGroup(
      id: "machine:simulator:\(device)", title: "iOS Simulator · Phone 99",
      kind: .simulator(device: device), project: nil, cpuPercent: 300, memoryBytes: 0,
      processes: [launchd.key])

    let proposal = try #require(ending(culprit, among: [launchd]))

    #expect(culprit.cleanupCommand == "Shut Down…")
    #expect(proposal.title == "Shut down \"iOS Simulator · Phone 99\"?")
    #expect(proposal.means == .shutDownSimulator(device: device))
    #expect(proposal.targets.map(\.process.pid) == [800])
  }

  @Test func `nothing is proposed for a simulator whose device is not known`() {
    let process = ProcessRecord.make(800, path: "/Library/CoreSimulator/launchd_sim")
    let culprit = LoadGroup(
      id: "machine:x", title: "something", kind: .simulator(device: nil), project: nil,
      cpuPercent: 300, memoryBytes: 0, processes: [process.key])

    #expect(culprit.cleanupCommand == nil)
    #expect(ending(culprit, among: [process]) == nil)
  }

  @Test func `a Culprit that is a Session is ended as that Session`() throws {
    let busy = session(.working)
    let culprit = LoadGroup(
      id: "session:\(busy.id)", title: "fix the build", kind: .session(busy.id), project: alpha,
      cpuPercent: 200, memoryBytes: 0, processes: [root.key, server.key])
    let proposer = proposer([root, server, worker], sessions: [busy], groups: [culprit])

    #expect(culprit.cleanupCommand == "End Session…")
    let asSession = try #require(proposer.proposal(for: .session(busy.id)))
    #expect(proposer.proposal(for: .group(culprit.id)) == asSession)
  }
}
