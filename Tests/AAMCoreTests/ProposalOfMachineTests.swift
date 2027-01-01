import AAMCore
import Foundation
import Testing

/// What a person is asked when a virtual machine is to end. It ignores a request to exit, and
/// ending it by force is a power cut for everything in it.
struct ProposalOfMachineTests {
  typealias Scene = VerdictScene

  static let machine = BelongingTests.machine
  static let quitText = "It is asked to quit, as with ⌘Q, and can ask about unsaved work."
  static let containersStop = Caution(
    key: "containers", text: "Every container and image build inside it stops.")
  static let everythingStops = Caution(
    key: "containers", text: "Everything that runs in the virtual machine stops.")
  static let powerCut = Caution(
    key: "containers",
    text: "Every container and image build inside it stops at once, as in a power cut.")
  static let powerCutWithCommand = Caution(
    key: "containers",
    text: "Every container and image build inside it stops at once, as in a power cut. "
      + "This stops it in order:")

  static func mayRun(in name: String) -> Caution {
    Caution(
      key: "containers",
      text: "A virtual machine may run in \(name). If one does, everything in it stops.")
  }

  // MARK: With an application

  /// What looks after Docker Desktop. The system does not take it for the application.
  static let supervisor = ProcessRecord.make(
    60, path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
  static let window = ProcessRecord.make(
    61, parent: 60,
    path:
      "/Applications/Docker.app/Contents/MacOS/Docker Desktop.app/Contents/MacOS/Docker Desktop",
    inDock: true)

  static let docker = BelongingTests.machine(of: "Docker Desktop").with {
    $0.processes += [supervisor, window]
  }

  func proposal(_ scene: Scene, ending pid: Int32 = 200, alone: Bool = false) throws
    -> CleanupProposal
  {
    try #require(scene.proposal(ending: pid, alone: alone))
  }

  @Test func `the machine of an application ends with that application, and gets no signal`() throws
  {
    let proposal = try proposal(Self.docker)

    #expect(proposal.title == "Quit \"Docker Desktop\"?")
    #expect(proposal.message == Self.quitText)
    #expect(proposal.applications == [Self.supervisor.key])
    #expect(proposal.targets.isEmpty)
    #expect(proposal.ending.map(\.process.pid) == [60, 61])
    #expect(proposal.cautions == [Self.containersStop])
    #expect(proposal.command == nil)
  }

  /// Everything else of the application is below that one.
  @Test func `the outermost process of an application is asked, whichever comes first`() throws {
    let scene = BelongingTests.machine(of: "Docker Desktop").with {
      $0.processes += [Self.window, Self.supervisor]
    }

    #expect(try proposal(scene).applications == [Self.supervisor.key])
  }

  @Test func `whoever quits the application itself is told about its machine`() throws {
    let proposal = try proposal(Self.docker, ending: 60)

    #expect(proposal.title == "Quit \"Docker Desktop\"?")
    #expect(proposal.cautions == [Self.containersStop])
    #expect(try self.proposal(Self.docker.with { $0.inducedLoad = [] }, ending: 60).cautions == [])
  }

  @Test func `a machine that has ended already does not stop with its application`() throws {
    let scene = Self.docker.with {
      $0.processes[0] = .make(200, path: Self.machine.executablePath, zombie: true)
    }

    #expect(try proposal(scene, ending: 60).cautions == [])
  }

  @Test func `a machine that works is work of its application`() throws {
    let scene = Self.docker.with { $0.idle[200] = VerdictRulesTests.busy(hours: 2) }

    #expect(
      try proposal(scene).cautions == [
        Caution(key: "busy:Docker Desktop", text: "Docker Desktop is working right now."),
        Self.containersStop,
      ])
  }

  @Test func `a machine cannot be ended alone`() {
    #expect(Self.docker.proposal(ending: 200, alone: true) == nil)
    #expect(Self.colima.proposal(ending: 200, alone: true) == nil)
  }

  @Test func `a machine whose application is gone ends by force`() throws {
    let proposal = try proposal(BelongingTests.machine(of: "Docker Desktop"))

    #expect(proposal.title == "End \"Docker Desktop\"?")
    #expect(proposal.signalled == [200])
    #expect(proposal.cautions == [Self.powerCut])
    #expect(proposal.command == nil)
  }

  @Test func `not every virtual machine is there for containers`() throws {
    let app = ProcessRecord.make(60, path: "/Applications/UTM.app/Contents/MacOS/UTM")

    let quitting = try proposal(
      BelongingTests.machine(of: "UTM").with { $0.processes.append(app) })
    let ending = try proposal(BelongingTests.machine(of: nil))

    #expect(quitting.applications == [app.key])
    #expect(quitting.cautions == [Self.everythingStops])
    #expect(ending.title == "End \"Virtual machine\"?")
    #expect(
      ending.cautions == [
        Caution(
          key: "containers",
          text: "Everything that runs in the virtual machine stops at once, as in a power cut.")
      ])
  }

  @Test func `a machine that its application has started itself ends with it as well`() throws {
    let app = ProcessRecord.make(60, path: "/Applications/UTM.app/Contents/MacOS/UTM")
    let qemu = ProcessRecord.make(
      200, parent: 60, path: "/Applications/UTM.app/Contents/XPCServices/qemu-system-aarch64")
    let scene = Scene(processes: [app, qemu])

    let proposal = try proposal(scene)

    #expect(proposal.applications == [app.key])
    #expect(proposal.leftToApplications == [qemu])
    #expect(proposal.keys == ["containers"])
  }

  @Test func `a tool that is an application itself stops its machine when it quits`() throws {
    let tart = ProcessRecord.make(
      200, path: "/opt/tart/tart.app/Contents/MacOS/tart", arguments: ["tart", "run", "example"])

    let proposal = try proposal(Scene(processes: [tart]))

    #expect(proposal.applications == [tart.key])
    #expect(proposal.cautions == [Self.everythingStops])
  }

  /// An application that nobody knows for its virtual machines, and what it has started.
  static func example(_ started: ProcessRecord..., mayRun: Int32? = nil) -> Scene {
    Scene(
      processes: [.make(60, path: "/Applications/Example.app/Contents/MacOS/Example")] + started,
      mayRunMachines: Set([mayRun].compactMap(\.self)))
  }

  /// It may ask about unsaved work and stop its machine in order, so nobody speaks of a power cut.
  @Test(arguments: [
    (example(mayRun: 60), mayRun(in: "Example")),
    (example(.make(200, parent: 60, path: "/opt/bin/sandbox"), mayRun: 200), mayRun(in: "sandbox")),
    (example(.make(210, parent: 60, path: agent.executablePath)), containersStop),
    (example(.make(210, parent: 60, path: "/opt/bin/colima")), containersStop),
    (example(.make(210, parent: 60, path: "/opt/bin/gvproxy")), containersStop),
    // macOS lets it run one, and that is the one it keeps running.
    (example(.make(210, parent: 60, path: agent.executablePath), mayRun: 210), containersStop),
  ])
  func `a machine in any application is told, and so is one that may run there`(
    scene: Scene, caution: Caution
  ) throws {
    let proposal = try proposal(scene, ending: 60)

    #expect(proposal.targets.isEmpty)
    #expect(proposal.cautions == [caution])
  }

  @Test func `the machine of an application says enough about what else may run one in it`() throws
  {
    let scene = Self.docker.with {
      $0.processes.append(
        .make(62, parent: 60, path: "/Applications/Docker.app/Contents/MacOS/com.docker.example"))
      $0.mayRunMachines = [60, 62, 200]
    }

    #expect(try proposal(scene).cautions == [Self.containersStop])
    #expect(
      try proposal(scene.with { $0.inducedLoad = [] }, ending: 60).cautions
        == [Self.mayRun(in: "Docker Desktop and 1 more")])
  }

  @Test func `whoever ends a machine and the application of another one is told of both`() throws {
    func cautions(_ machine: ProcessRecord, _ change: (inout Scene) -> Void = { _ in }) throws
      -> [Caution]
    {
      let scene = Self.docker.with {
        $0.processes.append(machine)
        change(&$0)
      }
      let subject = CleanupSubject.processes([Self.supervisor.key, machine.key])
      return try #require(scene.proposal(for: subject)).cautions.filter { $0.key == "containers" }
    }
    let vfkit = ProcessRecord.make(210, path: "/opt/bin/vfkit")
    let sandbox = ProcessRecord.make(210, path: "/opt/bin/sandbox")

    #expect(
      try cautions(vfkit) == [
        Caution(
          key: "containers",
          text: "Everything that runs in the virtual machine stops at once, as in a power cut."),
        Self.containersStop,
      ])
    // Of two with containers the one that says more is enough.
    #expect(try cautions(Self.agent) == [Self.powerCut])
    #expect(
      try cautions(sandbox) { $0.mayRunMachines = [210] }
        == [Self.containersStop, Self.mayRun(in: "sandbox")])
  }

  @Test func `a program that may run a machine is ended with a warning, and only then`() throws {
    let sandbox = VerdictRulesTests.sandbox
    let own = ProcessRecord.make(200, path: "/opt/bin/sandbox")

    #expect(try proposal(sandbox).cautions == [Self.mayRun(in: "sandbox")])
    #expect(try proposal(sandbox.with { $0.mayRunMachines = [] }).cautions == [])
    // That nobody knows is told only about what the app has found.
    let unknown = sandbox.with { $0.mayRunMachines = nil }
    #expect(try proposal(unknown).keys == ["machinesUnknown"])
    #expect(
      try proposal(
        unknown.with {
          $0.memory = .empty
          $0.processes = [own]
        }
      ).cautions == [])
  }

  @Test func `the application of another person is not asked`() throws {
    let scene = Self.docker.with {
      $0.processes[1] = .make(60, path: Self.supervisor.executablePath, user: 502)
      $0.processes[2] = .make(61, parent: 60, path: Self.window.executablePath, user: 502)
    }

    #expect(try proposal(scene).signalled == [200])
  }

  // MARK: Without one

  /// The process of Lima that holds the machine of Colima.
  static let agent = ProcessRecord.make(
    210, path: "/opt/bin/limactl", arguments: ["limactl", "hostagent"])

  static func lima(_ tool: String = "Colima", command: String? = "colima stop") -> Scene {
    Scene(
      processes: [machine, agent], parents: [200: 210],
      inducedLoad: [load(200, tool, holder: agent, command: command)])
  }

  static func load(
    _ pid: Int32, _ tool: String, holder: ProcessRecord? = nil, command: String?
  ) -> InducedLoad {
    InducedLoad(
      id: "virtual-machine:\(pid)", kind: .virtualMachine(tool: tool),
      title: "Virtual machine of \(tool)",
      program: Program(name: tool, part: "virtual machine", recordedName: tool),
      processes: [ProcessRecord.make(pid).key], holder: holder?.key, stopCommand: command)
  }

  static let colima = lima()

  @Test func `a machine of a command line tool comes with the command that stops it in order`()
    throws
  {
    let proposal = try proposal(Self.colima)

    #expect(proposal.title == "End \"Colima\"?")
    #expect(proposal.message == "Virtual machine. Idle for 3h 2m.")
    #expect(proposal.signalled == [200])
    #expect(proposal.cautions == [Self.powerCutWithCommand])
    #expect(proposal.command == "colima stop")
  }

  @Test(arguments: [
    ("Colima", "COLIMA_HOME='/work/machines' colima stop --profile 'web'"),
    ("Lima", "limactl stop 'web'"), ("Podman", "podman machine stop 'web'"),
    ("container", "container stop 'web'"),
  ])
  func `the command is the one of this very machine`(tool: String, command: String) throws {
    #expect(try proposal(Self.lima(tool, command: command)).command == command)
  }

  /// Its machine would go on.
  @Test func `an application that is only called like the tool is not asked`() throws {
    let app = ProcessRecord.make(60, path: "/Applications/Colima.app/Contents/MacOS/Colima")

    let proposal = try proposal(Self.colima.with { $0.processes.append(app) })

    #expect(proposal.applications.isEmpty)
    #expect(proposal.command == "colima stop")
  }

  @Test func `what holds the machine takes it along, whether it is ended alone or not`() throws {
    for alone in [true, false] {
      let proposal = try proposal(Self.colima, ending: 210, alone: alone)

      #expect(proposal.signalled == (alone ? [210] : [210, 200]))
      #expect(proposal.cautions == [Self.powerCutWithCommand])
      #expect(proposal.command == "colima stop")
    }
  }

  /// It has the machine that macOS runs for it, and both are one.
  @Test func `whoever ends the program that macOS runs a machine for is told the same`() throws {
    let vfkit = ProcessRecord.make(210, path: "/opt/podman/bin/vfkit")
    let scene = Scene(
      processes: [Self.machine, vfkit], parents: [200: 210],
      inducedLoad: [Self.load(200, "Podman", holder: vfkit, command: "podman machine stop 'web'")])

    let proposal = try proposal(scene, ending: 210)

    #expect(proposal.signalled == [210, 200])
    #expect(proposal.cautions == [Self.powerCutWithCommand])
    #expect(proposal.command == "podman machine stop 'web'")
    #expect(scene.proposal(ending: 210, alone: true) == nil)
  }

  @Test func `a machine goes by its tool among what ends`() throws {
    #expect(
      try proposal(Self.colima, ending: 210).ending.map(\.name)
        == ["Lima", "Colima · virtual machine"])
  }

  @Test func `without a command the dialog promises none`() throws {
    let proposal = try proposal(Self.lima(command: nil))

    #expect(proposal.cautions == [Self.powerCut])
    #expect(proposal.command == nil)
  }

  @Test func `a machine in the middle of something else is told as well`() throws {
    let script = ProcessRecord.make(100, path: "/opt/bin/example")
    let scene = Self.colima.with {
      $0.processes[1] = .make(
        210, parent: 100, path: "/opt/bin/limactl", arguments: ["limactl", "hostagent"])
      $0.processes.append(script)
    }

    let proposal = try proposal(scene, ending: 100)

    #expect(proposal.signalled == [100, 210, 200])
    #expect(proposal.cautions == [Self.powerCutWithCommand])
    #expect(proposal.command == "colima stop")
  }

  @Test func `one command is no help with two machines`() throws {
    let script = ProcessRecord.make(100, path: "/opt/bin/example")
    let second = ProcessRecord.make(201, parent: 100, path: "/opt/bin/vfkit")
    let scene = Self.colima.with {
      $0.processes[1] = .make(
        210, parent: 100, path: "/opt/bin/limactl", arguments: ["limactl", "hostagent"])
      $0.processes += [script, second]
    }
    let withCommand = scene.with {
      $0.inducedLoad.append(
        InducedLoad(
          id: "second", kind: .virtualMachine(tool: "Podman"), title: "Podman",
          program: Program(name: "Podman", recordedName: "Podman"), processes: [second.key],
          stopCommand: "podman machine stop 'work'"))
    }

    for scene in [scene, withCommand] {
      let proposal = try proposal(scene, ending: 100)

      #expect(proposal.command == nil)
      #expect(proposal.cautions == [Self.powerCut])
    }
  }

  @Test func `a Session that has started a machine takes it along`() throws {
    let scene = Scene.session(.idle, active: 2, Self.machine).with {
      $0.processes.append(
        .make(
          210, parent: 100, path: "/opt/bin/limactl", arguments: ["limactl", "hostagent"]))
      $0.parents = [200: 210]
      $0.inducedLoad = Self.colima.inducedLoad
    }

    let proposal = try #require(scene.proposal(for: .session(scene.id("a"))))

    #expect(proposal.signalled == [100, 210, 200])
    #expect(proposal.keys == ["containers"])
    #expect(proposal.command == "colima stop")
  }

  @Test func `a command that only uses containers is told apart from the machine`() throws {
    let docker = ProcessRecord.make(
      200, path: "/opt/bin/docker", arguments: ["docker", "compose", "up"])

    #expect(try proposal(Scene(processes: [docker])).keys == ["containerCommand"])
  }
}
