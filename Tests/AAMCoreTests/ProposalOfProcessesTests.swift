import AAMCore
import Foundation
import Testing

/// What a person is asked when several processes are to end together, such as those that something
/// has started while it was ending.
struct ProposalOfProcessesTests {
  typealias Scene = VerdictScene

  static let vite = ProposalOfProcessTests.vite
  static let esbuild = ProposalOfProcessTests.esbuild
  static let other = ProcessRecord.make(300, path: "/opt/bin/node", cwd: "/work/mobile", rss: 7)
  static let stray = ProcessRecord.make(310, path: "/opt/bin/node", rss: 1)

  static let scene = Scene.leftBehind(vite, esbuild, other, stray).with {
    $0.memory.sessions[SessionID(harness: .codex, value: "old")] = Memory.PastSession(
      project: Project(root: "/work/mobile"), title: nil, markers: [:],
      lastSeenAt: Scene.ago(hours: 5), endedAt: Scene.ago(hours: 5))
  }

  func proposal(_ scene: Scene = scene, ending processes: ProcessRecord...) throws
    -> CleanupProposal
  {
    try #require(scene.proposal(for: .processes(processes.map(\.key))))
  }

  @Test func `several processes end with what they have started`() throws {
    let proposal = try proposal(ending: Self.vite, Self.other)

    #expect(proposal.title == "End 2 processes?")
    #expect(proposal.message == "In 2 Projects.")
    #expect(proposal.signalled == [200, 300, 201])
    #expect(proposal.memoryBytes == 47)
    #expect(proposal.cautions.isEmpty)
    #expect(try self.proposal(ending: Self.stray).message == "Process. Idle for 3h 2m.")
    #expect(
      try self.proposal(ending: Self.stray, .make(310)).title == "End \"node\"?")
  }

  @Test func `one of them is asked about like any other process`() throws {
    let one = try proposal(ending: Self.vite)
    let same = try #require(Self.scene.proposal(ending: 200))

    #expect(one.title == same.title)
    #expect(one.message == same.message)
    #expect(one.ending == same.ending)
    #expect(one.cautions == same.cautions)
    // What another one of them has started anyway is not one more.
    #expect(try proposal(ending: Self.vite, Self.esbuild).title == "End \"vite\"?")
  }

  @Test func `each of them has its own sentence about what it does`() throws {
    let scene = Self.scene.with {
      $0.idle[300] = VerdictRulesTests.busy(minutes: 1)
      $0.idle[310] = VerdictRulesTests.seen(minutes: 4)
    }

    let proposal = try proposal(scene, ending: Self.vite, Self.other, Self.stray)

    // Two of them have the same name, and one may be gone when a person says yes.
    #expect(
      proposal.cautions == [
        Caution(key: "busy:node 300", text: "node is working right now."),
        Caution(key: "recent:node 310", text: "node worked 4 min ago."),
      ])
  }

  @Test func `an engine is not among them, because others need it`() throws {
    let scene = ProposalOfEngineTests.service(.working, more: Self.other)

    let proposal = try proposal(scene, ending: VerdictRulesTests.opencode, Self.other)

    #expect(proposal.signalled == [300])
    #expect(
      proposal.refused == [
        CleanupPlan.Refusal(process: VerdictRulesTests.opencode.key, reason: .sharedEngine)
      ])
    #expect(proposal.keys.isEmpty)
    let nothing = try self.proposal(scene, ending: VerdictRulesTests.opencode)
    #expect(!nothing.canProceed)
    #expect(nothing.refused.map(\.reason) == [.sharedEngine])
  }

  @Test func `those that are gone are left out, and without any there is nothing to ask`() throws {
    let gone = ProcessRecord.make(999)

    let proposal = try proposal(ending: gone, Self.other)

    #expect(proposal.signalled == [300])
    #expect(proposal.refused == [CleanupPlan.Refusal(process: gone.key, reason: .gone)])
    #expect(Self.scene.proposal(for: .processes([gone.key])) == nil)
  }

  @Test func `a virtual machine among them ends with its application`() throws {
    let scene = ProposalOfMachineTests.docker.with { $0.processes.append(Self.other) }

    let proposal = try proposal(scene, ending: ProposalOfMachineTests.machine, Self.other)

    #expect(proposal.signalled == [300])
    #expect(proposal.applications == [ProposalOfMachineTests.supervisor.key])
    #expect(
      proposal.cautions == [
        ProposalOfMachineTests.containersStop,
        Caution(
          key: "application:Docker Desktop",
          text: "Docker Desktop is asked to quit, as with ⌘Q. If it stays, so does what it started."
        ),
      ])
  }

  @Test func `the only one that is left may be an application`() throws {
    let scene = Scene(processes: [Scene.terminal, Scene.shell])

    let proposal = try proposal(scene, ending: .make(999), Scene.terminal)

    #expect(proposal.title == "Quit \"Example Terminal\"?")
    #expect(proposal.cautions.isEmpty)
  }
}
