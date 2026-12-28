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

  func proposer(
    _ processes: [ProcessRecord], sessions: [Session] = [], protected: Set<Int32> = []
  ) -> CleanupProposer {
    let snapshot = Snapshot(takenAt: epoch, processes: processes)
    let reading = Reading(
      snapshot: snapshot, sessions: sessions,
      inventory: Attributor().inventory(of: snapshot, sessions: sessions, memory: .empty))
    return CleanupProposer(
      reading: reading, planner: CleanupPlanner(ownUser: 501, protected: protected))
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
        .ending(session().id))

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
      proposer([root, server, worker], sessions: [session()]).ending(session().id))

    #expect(proposal.memoryBytes == 500)
  }

  @Test func `a Session without a title is called by its Project`() throws {
    let untitled = session(title: nil)

    let proposal = try #require(proposer([root], sessions: [untitled]).ending(untitled.id))

    #expect(proposal.title == "End the Session \"alpha\"?")
  }

  @Test func `ending a Session offers the command that reopens it`() throws {
    let resumable = session(resume: "claude --resume s1")

    let proposal = try #require(proposer([root], sessions: [resumable]).ending(resumable.id))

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

    let proposal = try #require(proposer([root], sessions: [busy]).ending(busy.id))

    #expect(proposal.cautions == [caution])
  }

  @Test func `a working Session is not described by when it was last active`() throws {
    let busy = session(.working)

    let proposal = try #require(proposer([root], sessions: [busy]).ending(busy.id))

    #expect(proposal.message == "Claude Code in alpha.")
  }

  @Test func `there is nothing to propose for a Session that is not there`() {
    #expect(proposer([bystander]).ending(session().id) == nil)
  }

  @Test func `what must not be ended is listed as left alone`() throws {
    let proposal = try #require(
      proposer([root, server, worker], sessions: [session()], protected: [100])
        .ending(session().id))

    #expect(proposal.refused == [CleanupPlan.Refusal(process: root.key, reason: .protected)])
    #expect(proposal.targets.map(\.process.pid) == [101, 102])
  }

  // MARK: Cleaning up findings

  @Test func `one finding is proposed by its name and the reason it is Stale`() throws {
    let idle = finding(
      .idleDevServer, .serverIdle(since: epoch.addingTimeInterval(-3 * 3600)),
      session: session().id, [server])

    let proposal = try #require(
      proposer([root, server, worker], sessions: [session()]).cleaningUp([idle]))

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
      proposer([root, server, worker, beta], sessions: [session()]).cleaningUp([first, second]))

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
    let proposer = proposer([root, server, one, other], sessions: [session()])

    #expect(
      proposer.cleaningUp([first])?.message
        == "Idle helper: no work for 2h 5m, the next adb command starts it.")
    #expect(proposer.cleaningUp([first, second])?.message == "They belong to no Project.")
    #expect(proposer.cleaningUp([first, inProject])?.message == "In 1 Project.")
  }

  @Test func `ending a virtual machine is said to end everything in it`() throws {
    let machine = ProcessRecord.make(
      710, path: "/opt/bin/com.apple.Virtualization.VirtualMachine", cwd: "/work/alpha")
    let forgotten = finding(
      .forgottenInducedLoad, .projectQuiet(since: epoch), title: machine.name, [machine])

    let proposal = try #require(
      proposer([root, machine], sessions: [session()]).cleaningUp([forgotten]))

    #expect(
      proposal.cautions == [
        "Everything that runs in the virtual machine ends with it, and what is not saved there "
          + "is lost."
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
    let left = StaleFinding.Reason.orphan(formerSession: nil, since: epoch)
    let idle = finding(.idleDevServer, .serverIdle(since: epoch), [server])
    let findings = [
      finding(.ownerlessLeftover, .zombie(parent: 100), [zombie], canCleanUp: false),
      finding(.forgottenInducedLoad, .projectQuiet(since: epoch), [machine]),
      finding(.ownerlessLeftover, left, [command]),
      // What it has started ends with it, whether the finding names that or not.
      finding(.ownerlessLeftover, left, [script]),
      // These two belong to no Project.
      finding(.idleHelper, .helperIdle(since: epoch, startsAgain: "it starts again"), [helper]),
      idle,
    ]

    let proposer = proposer(
      [root, server, worker, zombie, machine, command, script, started, helper, inHelper],
      sessions: [session()])

    #expect(proposer.cleanableTogether(findings) == [idle])
  }

  @Test func `a finding that cannot be cleaned up is left out`() throws {
    let zombie = ProcessRecord.make(105, parent: 100, path: "node", zombie: true)
    let stuck = finding(.ownerlessLeftover, .zombie(parent: 100), [zombie], canCleanUp: false)
    let idle = finding(.idleDevServer, .serverIdle(since: epoch), [server])
    let proposer = proposer([root, server, zombie], sessions: [session()])

    #expect(proposer.cleaningUp([stuck]) == nil)
    let proposal = try #require(proposer.cleaningUp([stuck, idle]))
    #expect(proposal.title == "Clean up \"node\"?")
    #expect(proposal.asked == [server.key])
  }

  @Test func `an Idle session among the findings is ended like any Session`() throws {
    let waiting = session(.waiting, resume: "claude --resume s1")
    let idle = finding(
      .idleSession, .sessionIdle(since: epoch.addingTimeInterval(-90_000)),
      title: "fix the build", session: waiting.id, [root, server, worker])

    let proposal = try #require(
      proposer([root, server, worker], sessions: [waiting]).cleaningUp([idle]))

    #expect(proposal.message == "Idle session in alpha: no activity for 1d 1h.")
    #expect(proposal.cautions == ["The Session \"fix the build\" is waiting for your answer."])
    #expect(proposal.resume.map(\.command) == ["claude --resume s1"])
  }

  @Test func `an older copy of a server is only probably left behind, and the proposal says so`()
    throws
  {
    let older = finding(
      .ownerlessLeftover, .olderDuplicate(of: 150), session: session().id, [server])

    let proposal = try #require(
      proposer([root, server], sessions: [session(.working)]).cleaningUp([older]))

    #expect(
      proposal.cautions == [
        "A newer copy of \"node\" runs in the same Session, so the older one is probably left "
          + "behind. If the Session still uses it, what it offers stops working there."
      ])
  }

  @Test func `the same caution is given once, however many findings it is about`() throws {
    let other = ProcessRecord.make(103, parent: 100, path: "/opt/bin/node")
    let first = finding(
      .ownerlessLeftover, .olderDuplicate(of: 150), session: session().id, [server])
    let second = finding(
      .ownerlessLeftover, .olderDuplicate(of: 151), session: session().id, [other])

    let proposal = try #require(
      proposer([root, server, other], sessions: [session()]).cleaningUp([first, second]))

    #expect(proposal.cautions.count == 1)
  }

  // MARK: Culprits

  @Test func `the web content of an application can be ended`() throws {
    let helper = ProcessRecord.make(700, path: "/System/WebKit/com.apple.WebKit.WebContent")
    let culprit = LoadGroup(
      id: "machine:web-content:com.example.app", title: "Web content of Example",
      kind: .pages(application: "com.example.app"), project: nil, cpuPercent: 120, memoryBytes: 0,
      processes: [helper.key])

    let proposal = try #require(proposer([helper, bystander]).ending(culprit))

    #expect(culprit.cleanupCommand == "End…")
    #expect(proposal.title == "End \"Web content of Example\"?")
    #expect(proposal.means == .endProcesses)
    #expect(proposal.targets.map(\.process.pid) == [700])
    #expect(proposal.targets.first?.kind == nil)
    #expect(
      proposal.cautions == [
        "The pages go blank or load again, depending on the application. "
          + "What was typed into a page and not saved is lost."
      ])
  }

  @Test func `a simulator is shut down by its device, not by ending its processes`() throws {
    let device = "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"
    let launchd = ProcessRecord.make(800, path: "/Library/CoreSimulator/launchd_sim")
    let culprit = LoadGroup(
      id: "machine:simulator:\(device)", title: "iOS Simulator · Phone 99",
      kind: .simulator(device: device), project: nil, cpuPercent: 300, memoryBytes: 0,
      processes: [launchd.key])

    let proposal = try #require(proposer([launchd]).ending(culprit))

    #expect(culprit.cleanupCommand == "Shut Down…")
    #expect(proposal.title == "Shut down \"iOS Simulator · Phone 99\"?")
    #expect(proposal.means == .shutDownSimulator(device: device))
    #expect(proposal.targets.map(\.process.pid) == [800])
  }

  @Test(arguments: [
    LoadGroup.Kind.simulator(device: nil), .virtualMachine(tool: "Docker Desktop"),
    .virtualMachine(tool: nil), .engine(.openCode), .application, .program,
  ])
  func `nothing is proposed for load that can only be shown`(kind: LoadGroup.Kind) {
    let process = ProcessRecord.make(800, path: "/usr/libexec/something")
    let culprit = LoadGroup(
      id: "machine:x", title: "something", kind: kind, project: nil, cpuPercent: 300,
      memoryBytes: 0, processes: [process.key])

    #expect(culprit.cleanupCommand == nil)
    #expect(proposer([process]).ending(culprit) == nil)
  }

  @Test func `a Culprit that is a Session is ended as that Session`() throws {
    let busy = session(.working)
    let culprit = LoadGroup(
      id: "session:\(busy.id)", title: "fix the build", kind: .session(busy.id), project: alpha,
      cpuPercent: 200, memoryBytes: 0, processes: [root.key, server.key])
    let proposer = proposer([root, server, worker], sessions: [busy])

    #expect(culprit.cleanupCommand == "End Session…")
    let asSession = try #require(proposer.ending(busy.id))
    #expect(proposer.ending(culprit) == asSession)
  }

  // MARK: Cleanup requests

  func request(_ targets: [ProcessRecord], by requester: SessionID? = nil) -> CleanupRequest {
    CleanupRequest(
      id: "r1", createdAt: epoch, requester: requester, reason: "not needed any more",
      targets: targets.map(\.key))
  }

  @Test func `a request is proposed with who asked and with what its targets started`() {
    let request = request([server], by: session().id)

    let proposal = proposer([root, server, worker], sessions: [session()]).answering(request)

    #expect(proposal.title == "Approve Cleanup request r1?")
    #expect(proposal.message == "Asked for by the Session \"fix the build\", Claude Code in alpha.")
    #expect(
      proposer([root, server, worker], sessions: [session()]).origin(of: request)
        == proposal.message)
    #expect(proposal.request == request)
    #expect(proposal.targets.map(\.process.pid) == [101, 102])
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `a request can come from a Session that has ended, or from outside any`() {
    let gone = SessionID(harness: .codex, value: "gone")
    let proposer = proposer([bystander])

    #expect(
      proposer.answering(request([bystander], by: gone)).message
        == "Asked for by a Session that has ended.")
    #expect(
      proposer.answering(request([bystander])).message == "Asked for from outside any Session.")
  }

  @Test func `a request that would end a whole Session says so, with what the Session is doing`() {
    let busy = session(.working, resume: "claude --resume s1")

    let proposal = proposer([root, server], sessions: [busy]).answering(request([root]))

    // The Session can be reopened, so the command for that is offered as when a person ends it.
    #expect(proposal.resume.map(\.command) == ["claude --resume s1"])

    #expect(
      proposal.cautions == [
        "This ends the whole Session \"fix the build\".",
        "The Session \"fix the build\" is working right now. "
          + "Ending it stops that work in the middle.",
      ])
  }

  @Test func `a request for another Session's processes says whose they are`() {
    let otherRoot = ProcessRecord.make(200, path: "/opt/bin/codex", terminal: true)
    let other = Session.make("s2", root: otherRoot, harness: .codex, title: "the other one")

    let proposal = proposer([root, server, otherRoot], sessions: [session(), other])
      .answering(request([server], by: other.id))

    #expect(
      proposal.cautions == [
        "Processes of the Session \"fix the build\" are among these, and it is not the one asking."
      ])
    #expect(proposal.resume.isEmpty)
  }

  @Test func `a request for what belongs to no Project or Session says so`() {
    let other = ProcessRecord.make(901, path: "/usr/libexec/another")

    let one = proposer([bystander]).answering(request([bystander]))
    let two = proposer([bystander, other]).answering(request([bystander, other]))

    #expect(one.cautions == ["1 of these processes belongs to no Project or Session."])
    #expect(two.cautions == ["2 of these processes belong to no Project or Session."])
  }

  @Test func `a request whose processes are gone has nothing left to end`() {
    let proposal = proposer([bystander]).answering(request([server]))

    #expect(!proposal.canProceed)
    #expect(proposal.refused == [CleanupPlan.Refusal(process: server.key, reason: .gone)])
  }
}
