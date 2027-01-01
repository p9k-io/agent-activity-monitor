import AAMCore
import Testing

/// Machines in a program of their application. That is asked to quit, whoever has started them.
extension ProposalOfMachineTests {
  static let orbStack = ProcessRecord.make(
    60, path: "/Applications/OrbStack.app/Contents/MacOS/OrbStack", inDock: true)

  /// The machine of OrbStack. It goes on without the application, and `orb` starts it without that.
  static func vmgr(parent: Int32 = 1) -> ProcessRecord {
    let path =
      "/Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper.app/Contents/MacOS/"
      + "OrbStack Helper"
    return .make(200, parent: parent, path: path, arguments: [path, "vmgr", "-handoff"])
  }

  /// Docker Desktop has an engine of its own, and before that it had another one, both beside the
  /// one of macOS.
  static let engines = [
    "/Applications/Docker.app/Contents/Helpers/Docker Sailor.app/Contents/MacOS/com.docker.sailor",
    "/Applications/Docker.app/Contents/MacOS/com.docker.krun",
  ]

  /// UTM runs every machine that is not Apple's in this one, and other tools of QEMU as well.
  static func utm(_ library: String = "qemu-aarch64-softmmu", pid: Int32 = 200) -> ProcessRecord {
    let app = "/Applications/UTM.app/Contents/"
    return .make(
      pid,
      path: app + "XPCServices/QEMUHelper.xpc/Contents/MacOS/QEMULauncher.app/Contents/MacOS/"
        + "QEMULauncher",
      arguments: [
        "QEMULauncher", app + "Frameworks/\(library).framework/Versions/A/\(library)", "example",
      ])
  }

  static let bundled: [(app: ProcessRecord, machine: ProcessRecord, caution: Caution)] = [
    (orbStack, vmgr(parent: 60), containersStop), (orbStack, vmgr(), containersStop),
    (supervisor, .make(200, parent: 60, path: engines[0]), containersStop),
    (supervisor, .make(200, parent: 60, path: engines[1]), containersStop),
    // Its file lies beside that of the application, and it is none itself.
    (supervisor, .make(200, path: engines[1]), containersStop),
    (.make(60, path: "/Applications/UTM.app/Contents/MacOS/UTM"), utm(), everythingStops),
    // Nobody has to know the application for that.
    (
      .make(60, path: "/Applications/Example.app/Contents/MacOS/Example"),
      .make(
        200, path: "/Applications/Example.app/Contents/Resources/bin/qemu-system-aarch64",
        arguments: ["qemu-system-aarch64", "-m", "4096"]),
      everythingStops
    ),
  ]

  @Test(arguments: bundled)
  func `a machine in a program of an application ends with that, whatever has started it`(
    app: ProcessRecord, machine: ProcessRecord, caution: Caution
  ) throws {
    // macOS lets the program run one, and this is the one it runs. Of whatever comes first, only the
    // application can be asked.
    for processes in [[app, machine], [machine, app]] {
      let scene = Scene(processes: processes, mayRunMachines: [200])

      let proposal = try proposal(scene)

      #expect(proposal.applications == [app.key])
      #expect(proposal.targets.isEmpty)
      #expect(proposal.cautions == [caution])
      #expect(proposal.command == nil)
      #expect(try self.proposal(scene, ending: 60).cautions == [caution])
      #expect(scene.proposal(ending: 200, alone: true) == nil)
    }
  }

  /// Rancher Desktop brings its own Lima, and macOS runs the machine that looks after. Nobody has to
  /// know the application for that either.
  @Test(arguments: ["Rancher Desktop", "Lima"])
  func `a machine that a program of an application holds ends with that`(tool: String) throws {
    let bundle = "/Applications/\(tool == "Lima" ? "Example" : tool).app/Contents/"
    let app = ProcessRecord.make(60, path: bundle + "MacOS/Example", inDock: true)
    let agent = ProcessRecord.make(
      210, path: bundle + "Resources/darwin/lima/bin/limactl", arguments: ["limactl", "hostagent"])
    let scene = Scene(
      processes: [app, agent, Self.machine], parents: [200: 210],
      inducedLoad: [Self.load(200, tool, holder: agent, command: "example stop")])

    let proposal = try proposal(scene)

    #expect(proposal.applications == [app.key])
    #expect(proposal.targets.isEmpty)
    #expect(proposal.cautions == [Self.containersStop])
    #expect(proposal.command == nil)
    #expect(try self.proposal(scene, ending: 60).cautions == [Self.containersStop])
  }

  /// It may have been started by its name, wherever its files are.
  @Test func `the machine of an application ends with that, whoever holds it`() throws {
    let app = ProcessRecord.make(
      60, path: "/Applications/Rancher Desktop.app/Contents/MacOS/Rancher Desktop", inDock: true)
    let scene = Self.lima("Rancher Desktop", command: "rdctl shutdown")

    #expect(try proposal(scene.with { $0.processes.append(app) }).applications == [app.key])
    #expect(try proposal(scene).signalled == [200])
    #expect(try proposal(scene).command == "rdctl shutdown")
  }

  @Test func `of an application that runs twice the one that has started the machine quits`() throws
  {
    let scene = Scene(processes: [
      .make(50, path: "/Applications/Example.app/Contents/MacOS/Example"),
      .make(60, path: "/Applications/Example.app/Contents/MacOS/Example"),
      .make(61, parent: 60, path: "/Applications/Example.app/Contents/Resources/worker"),
      .make(200, parent: 61, path: "/Applications/Example.app/Contents/Resources/bin/krunkit"),
    ])

    #expect(try proposal(scene).applications.map(\.pid) == [60])
  }

  @Test func `a machine that goes on without its application has a command for that`() throws {
    let scene = Scene(
      processes: [Self.vmgr()], inducedLoad: [Self.load(200, "OrbStack", command: "orb stop")])

    let proposal = try proposal(scene)

    #expect(proposal.title == "End \"OrbStack\"?")
    #expect(proposal.signalled == [200])
    #expect(proposal.cautions == [Self.powerCutWithCommand])
    #expect(proposal.command == "orb stop")
  }

  @Test func `a machine that was started in a terminal is not one of the terminal`() throws {
    let krunkit = ProcessRecord.make(200, parent: 90, path: "/opt/bin/krunkit", terminal: true)
    let scene = Scene(
      processes: [Scene.terminal, Scene.shell, krunkit],
      inducedLoad: [Self.load(200, "Podman", command: "podman machine stop 'web'")])

    let proposal = try proposal(scene)

    #expect(proposal.applications.isEmpty)
    #expect(proposal.signalled == [200])
    #expect(proposal.command == "podman machine stop 'web'")
  }
}
