import AAMCore
import Foundation
import Testing

/// What a person is asked when they want to end what heats the Mac. A group of load goes by a name,
/// and ten servers that have nothing to do with each other can share one.
struct ProposalOfGroupTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let helper = ProcessRecord.make(
    72, parent: 70,
    path: "/Applications/Example Browser.app/Contents/Helpers/Example Browser Helper.app/Contents/"
      + "MacOS/Example Browser Helper")

  /// The proposal for the group a process is in.
  func proposal(_ scene: Scene, with pid: Int32 = 200) throws -> CleanupProposal? {
    let group = try #require(
      scene.look.groups.first { $0.processes.contains { $0.pid == pid } })
    let proposal = scene.proposal(for: .group(group.id))
    if case .session = group.kind { return proposal }
    #expect(proposal.map { $0.id == "group:\(group.id)" } != false)
    return proposal
  }

  // MARK: One thing

  @Test func `a program with a single tree ends like that process`() throws {
    let scene = ProposalOfProcessTests.tree

    let proposal = try #require(try proposal(scene))
    let same = try #require(scene.proposal(ending: 200))

    #expect(proposal.title == "End \"vite\"?")
    #expect(proposal.message == same.message)
    #expect(proposal.ending == same.ending)
    #expect(proposal.cautions == same.cautions)
  }

  @Test func `programs of one name that hang below each other are a single tree`() throws {
    let scene = Scene(processes: [
      .make(200, path: "/opt/bin/worker"), .make(201, parent: 200, path: "/bin/sh"),
      .make(202, parent: 201, path: "/opt/bin/worker"),
      .make(203, parent: 90, path: "/opt/bin/worker", zombie: true),
    ])

    #expect(try proposal(scene)?.signalled == [200, 201, 202])
  }

  @Test func `several trees that only share a name are not one thing to end`() throws {
    let scene = Scene(processes: [
      .make(200, path: "/opt/bin/worker"), .make(201, path: "/opt/bin/worker"),
    ])

    #expect(try proposal(scene) == nil)
  }

  @Test func `a program that must not be ended says why`() throws {
    let scene = Scene(processes: [.make(200, path: "/usr/libexec/indexer", user: 0)])

    let proposal = try #require(try proposal(scene))

    #expect(!proposal.canProceed)
    #expect(proposal.message == "It belongs to macOS, not to you.")
  }

  @Test func `a group that is not there any more has no proposal`() {
    #expect(Scene().proposal(for: .group("machine:name:worker")) == nil)
  }

  // MARK: Sessions and engines

  @Test func `a Session without a window cannot be ended as a group either`() throws {
    let tool = ProcessRecord.make(201, parent: 200, path: "/bin/zsh")
    let scene = Rules.engine(runs: 0, tool).with {
      $0.sessions = [
        .make(
          "w", root: Rules.opencode, harness: .openCode, title: "Import job", ownsRoot: false,
          branches: [tool], engines: [Rules.opencode])
      ]
    }

    #expect(try proposal(scene, with: 201) == nil)
  }

  @Test func `an engine ends as a person asks for it`() throws {
    let proposal = try #require(
      try proposal(ProposalOfEngineTests.service(.working, more: ProposalOfEngineTests.tool)))

    #expect(proposal.title == "End the shared OpenCode service?")
    #expect(proposal.signalled == [200, 201])
    #expect(proposal.keys == ["serves:opencode"])
  }

  // MARK: Applications

  @Test func `an application quits, whatever parts it has`() throws {
    let scene = Scene(processes: [
      Scene.browser, Self.helper,
      // The system has started this part of it.
      .make(73, path: "/Applications/Example Browser.app/Contents/XPCServices/Sync"),
    ])

    let proposal = try #require(try proposal(scene, with: 73))

    #expect(proposal.title == "Quit \"Example Browser\"?")
    #expect(proposal.applications == [Scene.browser.key])
    #expect(proposal.targets.isEmpty)
    #expect(proposal.leftToApplications == [Self.helper])
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `an application that runs twice is not one thing to quit`() throws {
    let scene = Scene(processes: [
      Scene.browser, .make(71, path: Scene.browser.executablePath),
    ])

    #expect(try proposal(scene, with: 70) == nil)
  }

  @Test func `of an application that has quit, a part it left behind ends like a process`() throws {
    let left = ProcessRecord.make(72, path: Self.helper.executablePath)

    let proposal = try #require(try proposal(Scene(processes: [left]), with: 72))

    #expect(proposal.signalled == [72])
    #expect(proposal.applications.isEmpty)
  }

  // MARK: Virtual machines

  @Test func `a virtual machine ends with its application, or with a command that stops it`() throws
  {
    let docker = try #require(try proposal(ProposalOfMachineTests.docker))
    let colima = try #require(try proposal(ProposalOfMachineTests.colima))

    #expect(docker.title == "Quit \"Docker Desktop\"?")
    #expect(docker.applications == [ProposalOfMachineTests.supervisor.key])
    #expect(docker.targets.isEmpty)
    #expect(colima.title == "End \"Colima\"?")
    #expect(colima.command == "colima stop")
    // The application by its own name, with another process of it above the one with the icon.
    #expect(try proposal(ProposalOfMachineTests.docker, with: 61)?.ending == docker.ending)
  }

  // MARK: What the system runs for somebody

  static let pages = Caution(
    key: "pages",
    text: "The pages go blank or load again, depending on the application. "
      + "What was typed into a page and not saved is lost.")

  @Test func `the pages of an application go, and nothing else of it`() throws {
    let second = ProcessRecord.make(201, path: Rules.webContent.executablePath)
    let scene = Scene(
      processes: [Rules.webContent, second, Scene.browser], idle: [201: Rules.busy(minutes: 1)],
      inducedLoad: [
        InducedLoad(
          id: "web-content:com.example.browser",
          kind: .webContent(application: "com.example.browser"),
          title: "Web content of Example Browser",
          program: Program(
            name: "Example Browser", part: "page", recordedName: "Example Browser"),
          processes: [Rules.webContent.key, second.key])
      ])

    let proposal = try #require(try proposal(scene))

    #expect(proposal.title == "End \"Web content of Example Browser\"?")
    #expect(proposal.message == "These processes show the pages of the application.")
    #expect(proposal.signalled == [200, 201])
    // That macOS starts them again is what the caution about the pages says.
    #expect(
      proposal.cautions == [
        Caution(
          key: "busy:Web content of Example Browser",
          text: "Example Browser is working right now."), Self.pages,
      ])
  }

  @Test func `a simulator is shut down, so nobody is asked to exit`() throws {
    let first = ProcessRecord.make(
      200, path: Rules.simulator.executablePath, ignoresPoliteRequest: true)
    let app = ProcessRecord.make(201, parent: 200, path: ProposalOfProcessTests.app)
    let scene = Scene(
      processes: [first, app],
      inducedLoad: [
        InducedLoad(
          id: "simulator:X", kind: .simulator(device: "X"), title: "iOS Simulator · Phone 99",
          program: Program(name: "Simulator", part: "Phone 99", recordedName: "Simulator"),
          processes: [first.key, app.key])
      ])

    let proposal = try #require(try proposal(scene))

    #expect(proposal.title == "Shut down \"iOS Simulator · Phone 99\"?")
    #expect(proposal.means == .shutDownSimulator(device: "X"))
    #expect(proposal.ending.map(\.process.pid) == [200, 201])
    #expect(proposal.cautions.isEmpty)
    #expect(proposal.canProceed)
  }
}
