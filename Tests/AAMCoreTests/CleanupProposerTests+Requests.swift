import AAMCore
import Foundation
import Testing

/// What a person is asked when somebody has filed a Cleanup request.
extension CleanupProposerTests {
  func request(
    _ targets: [ProcessRecord], by requester: SessionID? = nil, in engine: HarnessID? = nil,
    status: CleanupRequest.Status = .pending
  ) -> CleanupRequest {
    CleanupRequest(
      id: "r1", createdAt: epoch, requester: requester, engine: engine,
      reason: "not needed any more", targets: targets.map(\.key), status: status)
  }

  func answering(
    _ request: CleanupRequest, among processes: [ProcessRecord], sessions: [Session] = [],
    protected: Set<Int32> = []
  ) throws -> CleanupProposal {
    try #require(
      proposer(processes, sessions: sessions, protected: protected, requests: [request])
        .proposal(for: .request(request.id)))
  }

  @Test func `a request is proposed with who asked and with what its targets started`() throws {
    let request = request([server], by: session().id)

    let proposal = try answering(
      request, among: [root, server, worker], sessions: [session()])

    #expect(proposal.title == "Approve Cleanup request r1?")
    #expect(proposal.message == "Asked for by the Session \"fix the build\", Claude Code in alpha.")
    #expect(
      proposer([root, server, worker], sessions: [session()]).origin(of: request)
        == proposal.message)
    #expect(proposal.request == request)
    #expect(proposal.targets.map(\.process.pid) == [101, 102])
    #expect(proposal.cautions == [Self.mayContinue])
  }

  @Test func `a request can come from a Session that has ended, or from outside any`() throws {
    let gone = SessionID(harness: .codex, value: "gone")

    #expect(
      try answering(request([bystander], by: gone), among: [bystander]).message
        == "Asked for by a Session that has ended.")
    #expect(
      try answering(request([bystander]), among: [bystander]).message
        == "Asked for from outside any Session.")
  }

  @Test func `a request filed in a shared service does not pretend to know the Session`() throws {
    let request = request([bystander], in: .openCode)

    #expect(
      try answering(request, among: [bystander]).message
        == "Asked for inside the shared OpenCode service. Which Session asked cannot be told.")
  }

  @Test func `a request that would end a whole Session says so, with what the Session is doing`()
    throws
  {
    let busy = session(.working, resume: "claude --resume s1")

    let proposal = try answering(request([root]), among: [root, server], sessions: [busy])

    // The Session can be reopened, so the command for that is offered as when a person ends it.
    #expect(proposal.resume.map(\.command) == ["claude --resume s1"])

    #expect(
      proposal.cautions.map(\.text) == [
        "This ends the whole Session \"fix the build\".",
        "The Session \"fix the build\" is working right now. "
          + "Ending it stops that work in the middle.",
      ])
  }

  @Test func `a request for another Session's processes says whose they are`() throws {
    let otherRoot = ProcessRecord.make(200, path: "/opt/bin/codex", terminal: true)
    let other = Session.make("s2", root: otherRoot, harness: .codex, title: "the other one")

    let proposal = try answering(
      request([server], by: other.id), among: [root, server, otherRoot],
      sessions: [session(), other])

    #expect(
      proposal.cautions == [
        Caution(
          key: "notAsking:claude-code:s1",
          text: "Processes of the Session \"fix the build\" are among these, and it is not the "
            + "one asking."),
        Self.mayContinue,
      ])
    #expect(proposal.resume.isEmpty)
  }

  @Test func `a request for what belongs to no Project or Session says so`() throws {
    let other = ProcessRecord.make(901, path: "/opt/bin/another")
    let one = ProcessRecord.make(902, path: "/opt/bin/one")

    func cautions(_ processes: ProcessRecord...) throws -> [Caution] {
      try answering(request(processes), among: processes).cautions
    }

    #expect(
      try cautions(one) == [
        Caution(
          key: "nowhere", text: "1 of these processes belongs to no Project or Session.")
      ])
    #expect(
      try cautions(one, other) == [
        Caution(key: "nowhere", text: "2 of these processes belong to no Project or Session.")
      ])
  }

  @Test func `a request whose processes are gone has nothing left to end`() throws {
    let proposal = try answering(request([server]), among: [bystander])

    #expect(!proposal.canProceed)
    #expect(proposal.refused == [CleanupPlan.Refusal(process: server.key, reason: .gone)])
  }

  @Test func `a request that was decided is not proposed again`() {
    for status in [CleanupRequest.Status.done, .denied] {
      let decided = request([bystander], status: status)

      #expect(
        proposer([bystander], requests: [decided]).proposal(for: .request(decided.id)) == nil)
    }
  }

  @Test func `a request does not end an engine, only a person who asks for it by itself does`()
    throws
  {
    let scene = VerdictRulesTests.engine(
      runs: 1, .make(201, parent: 200, path: "/opt/bin/worker")
    ).with {
      $0.requests = [request([VerdictRulesTests.opencode, $0.processes[2]])]
    }

    let proposal = try #require(scene.proposal(for: .request("r1")))

    #expect(proposal.signalled == [201])
    #expect(
      proposal.refused == [
        CleanupPlan.Refusal(process: VerdictRulesTests.opencode.key, reason: .sharedEngine)
      ])
  }
}
