import AAMCore
import Foundation
import Testing

/// Whose a process is, in the order in which the answers are tried.
struct BelongingTests {
  typealias Scene = VerdictScene

  @Test(arguments: ["reordercap", "rawshark", "captype"])
  func `a Session can use a Wireshark tool on its own`(file: String) throws {
    let tool = ProcessRecord.make(
      200, path: "/Applications/Wireshark.app/Contents/MacOS/" + file,
      arguments: [file, "example.pcap"], markers: ["ID": "a"])
    let scene = Scene.session(.working, tool)
    let profile = try #require(scene.profile(of: 200))
    #expect(profile.belonging == Self.checkout)
    #expect(profile.program.name == file)
    let proposal = try #require(scene.proposal(ending: 200))
    #expect(proposal.applications.isEmpty)
  }

  @Test func `the name of a capture file cannot make captype a part of Wireshark`() {
    let folder = "/Applications/Wireshark.app/Contents/MacOS/"
    let app = ProcessRecord.make(100, path: folder + "Wireshark")
    let tool = ProcessRecord.make(
      200, parent: 100, path: folder + "captype", arguments: ["captype", "lsp-proxy"])
    #expect(ProgramCatalog.standard.program(of: tool).name == "captype")
    #expect(ProgramCatalog.learned([app, tool]).program(of: tool).name == "Wireshark")
  }

  struct Case: Sendable, CustomTestStringConvertible {
    let whose: String
    let belonging: Belonging
    let pid: Int32
    let scene: Scene

    init(_ whose: String, _ belonging: Belonging, of pid: Int32 = 200, in scene: Scene) {
      self.whose = whose
      self.belonging = belonging
      self.pid = pid
      self.scene = scene
    }

    var testDescription: String { whose }
  }

  static let checkout = Belonging.session(
    SessionID(harness: .claudeCode, value: "a"), title: "Checkout redesign",
    project: Project(root: Scene.storefront))
  static let terminal = Belonging.application("Example Terminal")
  static let sync = Belonging.backgroundItem("com.example.sync")
  static let machine = ProcessRecord.make(
    200,
    path: "/System/Library/Frameworks/Virtualization.framework/XPCServices/"
      + "com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/"
      + "com.apple.Virtualization.VirtualMachine")
  static let docker = "/Applications/Docker.app/Contents/Resources/bin/docker"
  static let kubectl = "/Applications/Docker.app/Contents/Resources/bin/kubectl"

  static func load(
    _ kind: InducedLoad.Kind, of program: String, _ process: ProcessRecord
  ) -> InducedLoad {
    InducedLoad(
      id: "load", kind: kind, title: program,
      program: Program(name: program, recordedName: program), processes: [process.key])
  }

  static func machine(of tool: String?) -> Scene {
    Scene(
      processes: [machine],
      inducedLoad: [load(.virtualMachine(tool: tool), of: tool ?? "Virtual machine", machine)])
  }

  static let cases: [Case] = [
    Case(
      "what a Session has started", checkout,
      in: .session(.working, .make(200, parent: 100, path: "/opt/bin/worker"))),
    Case(
      "an application a Session has started", checkout,
      in: .session(
        .working,
        .make(200, parent: 100, path: "/Applications/Example.app/Contents/MacOS/Example"))),
    Case(
      "what a Session left behind", .project(Project(root: Scene.storefront)),
      in: .leftBehind(.make(200, path: "/opt/bin/worker", markers: ["ID": "gone"]))),
    Case(
      "a tool from an application that a Session left running", checkout,
      in: .session(.working, .make(200, path: kubectl, markers: ["ID": "a"]))),
    Case(
      "a build that has the Java of an application, left behind",
      .project(Project(root: Scene.storefront)),
      in: .leftBehind(
        .make(
          200, path: SystemPlacesTests.java, arguments: SystemPlacesTests.gradle,
          markers: ["ID": "gone"]))),
    Case(
      "the database of an application that a Session has opened", .application("Postgres"),
      in: .session(
        .working,
        .make(
          200, path: "/Applications/Postgres.app/Contents/Versions/18/bin/postgres",
          markers: ["ID": "a"]))),
    Case(
      "what an engine runs for nobody in particular", .engine(.openCode), of: 201,
      in: VerdictRulesTests.engine(runs: 1, .make(201, parent: 200, path: "/opt/bin/worker"))),
    Case(
      "an engine somebody started in a terminal application", .engine(.openCode),
      in: Scene(
        processes: [
          Scene.terminal, Scene.shell, .make(200, parent: 90, path: "/opt/bin/opencode"),
        ],
        engines: [
          Engine(
            root: ProcessRecord.make(200).key, harness: .openCode, comesBack: false)
        ])),

    Case(
      "the virtual machine of Docker Desktop, which macOS runs for it",
      .application("Docker Desktop"), in: machine(of: "Docker Desktop")),
    Case(
      "that of somebody else", .application("Docker Desktop"),
      in: machine(of: "Docker Desktop").with {
        $0.processes = [.make(200, path: machine.executablePath, user: 502)]
      }),
    Case("the virtual machine of OrbStack", .application("OrbStack"), in: machine(of: "OrbStack")),
    Case(
      "the virtual machine of Rancher Desktop", .application("Rancher Desktop"),
      in: machine(of: "Rancher Desktop")),
    Case("the virtual machine of UTM", .application("UTM"), in: machine(of: "UTM")),
    Case("a virtual machine of a command line tool", .unknown, in: machine(of: "Colima")),
    Case("a virtual machine nobody knows the tool of", .unknown, in: machine(of: nil)),
    Case(
      "the virtual machine of a command line tool that a Session has started", checkout,
      in: Scene.session(
        .working, machine,
        .make(
          210, path: "/opt/bin/limactl", arguments: ["limactl", "hostagent"], markers: ["ID": "a"])
      ).with {
        $0.parents = [200: 210]
        $0.inducedLoad = [load(.virtualMachine(tool: "Colima"), of: "Colima", machine)]
      }),
    Case(
      "a page of Safari", .application("Safari"),
      in: Scene(
        processes: [VerdictRulesTests.webContent],
        inducedLoad: [
          load(
            .webContent(application: "com.apple.Safari"), of: "Safari",
            VerdictRulesTests.webContent)
        ])),
    Case(
      "what runs in a simulator", .application("Simulator"),
      in: Scene(
        processes: [.make(200, path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/a")],
        inducedLoad: [
          load(.simulator(device: nil), of: "Simulator", .make(200))
        ])),

    Case(
      "the first process of the Mac", .macOS, of: 1,
      in: Scene(processes: [.make(1, parent: 0, path: "/sbin/launchd", user: 0)])),
    Case(
      "a service of macOS", .macOS,
      in: Scene(processes: [.make(200, path: "/usr/libexec/exampled")])),
    Case(
      "a program of macOS that root runs in a terminal", .macOS,
      in: .init(processes: [
        Scene.terminal, Scene.shell,
        .make(200, parent: 90, path: "/usr/bin/sudo", user: 0, terminal: true),
      ])),
    Case(
      "a program of somebody else", .otherUser(502),
      in: Scene(processes: [.make(200, path: "/opt/bin/worker", user: 502)])),
    Case(
      "an application somebody else has opened", .otherUser(502), of: 70,
      in: Scene(processes: [
        .make(70, path: Scene.browser.executablePath, user: 502)
      ])),

    Case(
      "an application", .application("Example Browser"), of: 70,
      in: Scene(processes: [Scene.browser])),
    Case(
      "a helper of an application", .application("Example Browser"),
      in: Scene(processes: [
        .make(
          200, path: "/Applications/Example Browser.app/Contents/Frameworks/Example Browser Helper")
      ])),
    Case(
      "a helper of an application that launchd runs under a label", .application("Example"),
      in: Scene(
        processes: [.make(200, path: "/Applications/Example.app/Contents/Helpers/example-agent")],
        launch: Scene.item())),
    Case(
      "a shell in a terminal application", terminal, of: 90,
      in: Scene(processes: [Scene.terminal, Scene.shell])),
    Case(
      "a tool of macOS that a person runs in a terminal application", terminal,
      in: Scene(processes: [
        Scene.terminal, Scene.shell,
        .make(200, parent: 90, path: "/usr/bin/caffeinate", terminal: true),
      ])),
    Case(
      "a command that only lies in another application", terminal,
      in: Scene(processes: [
        Scene.terminal, Scene.shell,
        .make(200, parent: 90, path: docker, arguments: ["docker", "ps"], terminal: true),
      ])),
    Case(
      "a tool that an application has started", .application("Example Editor"),
      in: Scene(processes: [
        SystemPlacesTests.editor, SystemPlacesTests.editorHelper,
        .make(200, parent: 11, path: SystemPlacesTests.search),
      ])),
    Case(
      "a script with an icon in the Dock", .application("viewer.py"),
      in: Scene(processes: [
        .make(
          200, path: "/opt/bin/python3", arguments: ["python3", "/work/tools/viewer.py"],
          inDock: true)
      ])),

    Case(
      "what launchd runs under a label", sync,
      in: Scene(processes: [.make(200, path: "/opt/bin/example")], launch: Scene.item())),
    Case(
      "what that has started", sync, of: 202,
      in: Scene(
        processes: [
          .make(200, path: "/opt/bin/example"), .make(201, parent: 200, path: "/bin/sh"),
          .make(202, parent: 201, path: "/opt/bin/worker"),
        ], launch: Scene.item())),
    Case(
      "what a person runs in a terminal below that", sync, of: 201,
      in: Scene(
        processes: [
          .make(200, path: "/opt/homebrew/bin/tmux"),
          .make(201, parent: 200, path: "/bin/zsh", terminal: true),
        ], launch: Scene.item())),
    Case(
      "a script nobody waits for any more", .unknown,
      in: Scene(processes: [.make(200, path: "/bin/bash", arguments: ["bash", "/work/a.sh"])])),
    Case(
      "a tool nobody knows", .unknown,
      in: Scene(processes: [.make(200, path: "/opt/bin/example")])),
  ]

  @Test(arguments: cases)
  func `a process belongs to the first of them that has to do with it`(row: Case) {
    #expect(row.scene.profiler.profile(of: row.pid)?.belonging == row.belonging)
  }

  /// Docker Desktop puts a link to it into the path.
  @Test func `a tool that lies in an application is asked about by its own name`() throws {
    let scene = Scene(processes: [
      Scene.terminal, Scene.shell,
      .make(
        200, parent: 90, path: Self.kubectl, arguments: ["kubectl", "port-forward", "svc/example"],
        terminal: true),
    ])

    let profile = try #require(scene.profile(of: 200))

    #expect(profile.program.label == "kubectl")
    #expect(profile.belonging == Self.terminal)
    #expect(profile.verdict.reason == "Idle for 3h 2m.")
    #expect(scene.proposal(ending: 200)?.title == "End \"kubectl\"?")
  }

  @Test func `processes that were given to each other belong to nobody and hang nothing`() {
    let scene = Scene(
      processes: [.make(200, path: "/opt/bin/one"), .make(201, parent: 200, path: "/opt/bin/two")],
      parents: [200: 201])

    #expect(scene.profiler.profiles().map(\.belonging) == [.unknown, .unknown])
  }
}
