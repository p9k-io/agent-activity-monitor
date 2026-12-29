import AAMCore
import Foundation
import Testing

/// What a person would count of a Cleanup: the findings they chose, the Session, the trees.
struct ProposalThingsTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let tree = ProposalOfProcessTests.tree

  func things(_ proposal: CleanupProposal?) -> [Set<Int32>]? {
    proposal?.things.map { Set($0.map(\.pid)) }
  }

  @Test func `a process is one thing with all it has started`() {
    #expect(things(Self.tree.proposal(ending: 200)) == [[200, 201, 202]])
    #expect(things(Self.tree.proposal(ending: 200, alone: true)) == [[200]])
  }

  @Test func `several processes are as many things as there are trees among them`() {
    let other = ProcessRecord.make(300, path: "/opt/bin/other", cwd: Scene.storefront)
    let scene = Self.tree.with { $0.processes.append(other) }
    let keys = scene.processes.filter { [200, 201, 300].contains($0.pid) }.map(\.key)

    #expect(things(scene.proposal(for: .processes(keys))) == [[200, 201, 202], [300]])
  }

  @Test func `each finding is one thing`() {
    let scene = Scene.leftBehind(
      Rules.left, .make(210, path: "/opt/bin/importer", markers: Rules.ofGone))

    let things = things(scene.proposal(for: ConfirmedProposalTests.findings(of: scene)))

    #expect(things.map(Set.init) == [[200], [210]])
  }

  /// The app may have been started from it meanwhile. Nobody would count what stays.
  @Test func `a finding of which nothing may end is no thing`() {
    let scene = Scene.leftBehind(
      Rules.left, .make(210, path: "/opt/bin/importer", markers: Rules.ofGone))
    let now = scene.with { $0.protected = [210] }

    let proposal = now.proposal(for: ConfirmedProposalTests.findings(of: scene))

    #expect(proposal?.title == "Clean up 2 findings?")
    #expect(things(proposal) == [[200]])
  }

  @Test func `a Session is one thing`() {
    let scene = Scene.session(.idle, active: 5, Rules.server)

    #expect(things(scene.proposal(for: .session(scene.id("a")))) == [[100, 200]])
  }

  /// What has started since the dialog was made is not ended, so it keeps nothing from being gone.
  @Test func `what nobody has seen belongs to nothing they have agreed to`() throws {
    let now = Self.tree.with {
      $0.processes.append(.make(203, parent: 200, path: "/opt/bin/new", cwd: Scene.storefront))
    }
    let subject = ConfirmedProposalTests.ofVite
    let shown = try #require(Self.tree.proposal(for: subject))

    let confirmed = now.look.proposer.confirm(shown, for: subject).confirmed

    #expect(things(confirmed) == [[200, 201, 202]])
  }
}
