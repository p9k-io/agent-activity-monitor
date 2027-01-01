import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Hands out prepared lists of open files one after another, and goes on with the last one.
private final class FilesInTurn: OpenFileListing, @unchecked Sendable {
  private let lock = NSLock()
  private var remaining: [[String]]
  private var asked = 0

  init(_ lists: [String]...) {
    remaining = lists
  }

  var timesAsked: Int { lock.withLock { asked } }

  func openFiles(of pid: Int32) -> [String] {
    lock.withLock {
      asked += 1
      return remaining.count > 1 ? remaining.removeFirst() : remaining[0]
    }
  }

  func firstMappedFile(of pid: Int32, where matches: (String) -> Bool) -> String? { nil }
}

struct VirtualMachineLinkerTests {
  let machine =
    "/System/Library/Frameworks/Virtualization.framework/XPCServices/"
    + "com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/"
    + "com.apple.Virtualization.VirtualMachine"
  static let docker = "/Users/dev/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"

  /// What the linker makes of one machine that holds these files open.
  func load(holding files: [String]) throws -> InducedLoad {
    let linker = VirtualMachineLinker(files: DeclaredOpenFiles(byPID: [30: files]))
    return try #require(linker.inducedLoad(in: .of(.make(30, path: machine))).first)
  }

  @Test func `a virtual machine is named after the tool whose disk image it runs`() {
    let files = DeclaredOpenFiles(byPID: [
      30: [Self.docker],
      31: ["/Users/dev/.local/share/containers/podman/machine/applehv/machine.raw"],
    ])

    let loads = VirtualMachineLinker(files: files)
      .inducedLoad(in: .of(.make(30, path: machine), .make(31, path: machine)))

    #expect(
      loads.map(\.title) == ["Virtual machine of Docker Desktop", "Virtual machine of Podman"])
    #expect(
      loads.map(\.kind) == [
        .virtualMachine(tool: "Docker Desktop"), .virtualMachine(tool: "Podman"),
      ])
  }

  /// The person who runs it calls it that, and so does the tool itself.
  @Test(arguments: ["containers/web/rootfs.ext4", "machines/web/rootfs.ext4"])
  func `a machine of Apple's own tool for containers is told as well`(file: String) throws {
    let folder = "/Users/dev/Library/Application Support/com.apple.container/"

    let load = try load(holding: ["/dev/null", folder + file])

    #expect(load.title == "Virtual machine of container")
    #expect(load.kind == .virtualMachine(tool: "container"))
  }

  @Test func `a disk image that is mapped and not open tells the tool as well`() throws {
    let files = DeclaredOpenFiles(
      byPID: [30: ["/dev/null"]], mapped: [30: ["/usr/lib/dyld", Self.docker]])

    let load = try #require(
      VirtualMachineLinker(files: files).inducedLoad(in: .of(.make(30, path: machine))).first)

    #expect(load.kind == .virtualMachine(tool: "Docker Desktop"))
  }

  @Test func `a virtual machine counts as the program a person installed`() throws {
    let program = try load(holding: ["/dev/null", Self.docker]).program

    #expect(
      program
        == Program(
          name: "Docker Desktop", part: "virtual machine", recordedName: "Docker Desktop"))
  }

  @Test func `a virtual machine nobody recognises is still named for what it is`() throws {
    let load = try load(holding: ["/dev/null"])

    #expect(load.title == "Virtual machine")
    #expect(load.kind == .virtualMachine(tool: nil))
    #expect(load.program == Program(name: "Virtual machine", recordedName: "Virtual machine"))
    #expect(load.processes.map(\.pid) == [30])
  }

  /// Podman runs its machines in this one on a Mac since version 6.0, unless it is told otherwise.
  static let krunkit = ProcessRecord.make(
    30, path: "/opt/podman/bin/krunkit", arguments: ["/opt/podman/bin/krunkit", "--cpus", "4"])

  @Test func `a machine that runs in a program of its own counts as its tool as well`() throws {
    let image = "/Users/dev/.local/share/containers/podman/machine/libkrun/web-arm64.raw"
    let linker = VirtualMachineLinker(
      files: DeclaredOpenFiles(byPID: [30: ["/dev/null", image]]))

    let load = try #require(linker.inducedLoad(in: .of(Self.krunkit)).first)

    #expect(load.title == "Virtual machine of Podman")
    #expect(load.kind == .virtualMachine(tool: "Podman"))
    #expect(
      load.program == Program(name: "Podman", part: "virtual machine", recordedName: "Podman"))
    #expect(load.processes == [Self.krunkit.key])
    #expect(load.stopCommand == "podman machine stop 'web'")
  }

  /// The machine of OrbStack runs in this one, and `orb stop` stops everything of OrbStack.
  static let vmgr: ProcessRecord = {
    let path =
      "/Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper.app/Contents/MacOS/"
      + "OrbStack Helper"
    return .make(30, path: path, arguments: [path, "vmgr", "-handoff"])
  }()

  static let bundle = "/Applications/Docker.app/Contents/"

  /// Programs that only one tool has, with a machine in them. An application stops its machine when
  /// it quits, and has no command for when it is gone.
  static let programs: [(process: ProcessRecord, tool: String, command: String?)] = [
    (vmgr, "OrbStack", "orb stop"),
    (
      .make(30, path: bundle + "Helpers/Docker Sailor.app/Contents/MacOS/com.docker.sailor"),
      "Docker Desktop", nil
    ),
    (.make(30, path: bundle + "MacOS/com.docker.krun"), "Docker Desktop", nil),
    (
      .make(
        30,
        path: "/Applications/UTM.app/Contents/XPCServices/QEMUHelper.xpc/Contents/MacOS/"
          + "QEMULauncher.app/Contents/MacOS/QEMULauncher",
        arguments: ["QEMULauncher", "/opt/lib/qemu-aarch64-softmmu"]),
      "UTM", nil
    ),
  ]

  @Test(arguments: programs)
  func `a program that only one tool has tells whose machine it is`(
    process: ProcessRecord, tool: String, command: String?
  ) throws {
    let files = CountingFiles()

    let load = try #require(VirtualMachineLinker(files: files).inducedLoad(in: .of(process)).first)

    #expect(load.title == "Virtual machine of \(tool)")
    #expect(load.kind == .virtualMachine(tool: tool))
    #expect(load.processes == [process.key])
    #expect(load.holder == nil)
    #expect(load.stopCommand == command)
    // Its files would say no more.
    #expect(files.timesAsked == 0)
  }

  static let emulator = "qemu-system-aarch64"

  /// A program with a machine in it that nobody has heard of, what it is called, and what it counts
  /// as. An application brings such a program along for itself.
  static let unknown: [(process: ProcessRecord, title: String, program: Program)] = [
    (krunkit, "krunkit", Program(name: "krunkit", recordedName: "krunkit")),
    (.make(30, path: "/opt/bin/" + emulator), "QEMU", Program(name: "QEMU", recordedName: "QEMU")),
    (
      .make(30, path: "/Applications/Example.app/Contents/Resources/bin/" + emulator),
      "Virtual machine of Example",
      Program(name: "Example", part: "virtual machine", recordedName: "Example")
    ),
  ]

  @Test(arguments: unknown)
  func `one that nobody recognises keeps the name of its program or application`(
    process: ProcessRecord, title: String, program: Program
  ) throws {
    let linker = VirtualMachineLinker(files: DeclaredOpenFiles(byPID: [30: ["/dev/null"]]))

    let load = try #require(linker.inducedLoad(in: .of(process)).first)

    #expect(load.title == title)
    #expect(load.kind == .virtualMachine(tool: nil))
    #expect(load.program == program)
    #expect(load.stopCommand == nil)
  }

  /// The files a machine of Lima holds open, and the tool it is a machine of.
  static let machines: [(files: [String], tool: String)] = [
    // Where they usually are.
    (["/Users/dev/.colima/_lima/colima/cidata.iso"], "Colima"),
    (["/Users/dev/.lima/default/diffdisk", "/Users/dev/.lima/default/cidata.iso"], "Lima"),
    // A profile of Colima is a machine of its own.
    (["/Users/dev/.colima/_lima/colima-builds/cidata.iso"], "Colima"),
    // In folders of a person's own.
    (["/private/tmp/example/_lima/colima/cidata.iso"], "Colima"),
    (["/Volumes/Machines/ubuntu/cidata.iso"], "Lima"),
    // A disk that several machines can use lies outside the folder of the machine, and its own
    // folder can be called anything.
    (
      [
        "/private/tmp/example/_lima/_disks/colima/datadisk",
        "/private/tmp/example/_lima/colima/diffdisk",
        "/private/tmp/example/_lima/colima/cidata.iso",
      ], "Colima"
    ),
    (["/Users/dev/.lima/_disks/colima/datadisk", "/Users/dev/.lima/web/cidata.iso"], "Lima"),
    // Neither the folder around it nor a name that begins the same makes it one of Colima.
    (["/Users/dev/.colima/_lima/web/cidata.iso"], "Lima"),
    (["/Users/dev/.lima/colimata/cidata.iso"], "Lima"),
    // Rancher Desktop brings its own Lima, which has only this machine.
    (["\(rancher)/0/diffdisk", "\(rancher)/0/cidata.iso"], "Rancher Desktop"),
    (["/Volumes/Machines/rancher-desktop/lima/0/cidata.iso"], "Rancher Desktop"),
    (["\(rancher)/web/cidata.iso"], "Lima"), (["/Users/dev/.lima/0/cidata.iso"], "Lima"),
  ]

  static let rancher = "/Users/dev/Library/Application Support/rancher-desktop/lima"

  @Test(arguments: machines)
  func `a machine of Lima or Colima is told by its folder`(files: [String], tool: String) throws {
    let load = try load(holding: files)

    #expect(load.kind == .virtualMachine(tool: tool))
    #expect(load.program.name == tool)
  }

  @Test func `a folder that is only called like that of Lima makes no machine of Lima`() throws {
    #expect(
      try load(holding: ["/Users/dev/.lima/notes/disk.raw", "/Users/dev/.colima/disk.raw"]).kind
        == .virtualMachine(tool: nil))
    // This one lies in no folder that would be the one of a machine.
    #expect(try load(holding: ["/cidata.iso"]).kind == .virtualMachine(tool: nil))
  }

  @Test func `what a person shares with a machine does not make it one of another tool`() throws {
    // A machine opens its own disks before anything that is shared with it.
    let shared = "/Users/dev/work/machines/colima/cidata.iso"

    #expect(
      try load(holding: [Self.docker, shared]).kind == .virtualMachine(tool: "Docker Desktop"))
    #expect(
      try load(holding: ["/Users/dev/.lima/web/cidata.iso", Self.docker]).kind
        == .virtualMachine(tool: "Lima"))
    // An image somebody made for a machine of UTM can have that name as well.
    let image = "/Users/dev/Library/Containers/com.utmapp.UTM/Data/Documents/x.utm/Data/cidata.iso"
    #expect(try load(holding: [image]).kind == .virtualMachine(tool: "UTM"))
  }

  @Test func `the tool behind a virtual machine is looked up once`() {
    let files = CountingFiles(open: [30: ["/x/com.docker.docker/Docker.raw"]])
    let linker = VirtualMachineLinker(files: files)
    let snapshot = Snapshot.of(.make(30, path: machine))

    _ = linker.inducedLoad(in: snapshot)
    let asked = files.timesAsked
    _ = linker.inducedLoad(in: snapshot)

    #expect(files.timesAsked == asked)
  }

  /// A look at the machine, so many seconds after it started.
  func look(after seconds: TimeInterval) -> Snapshot {
    Snapshot(
      takenAt: epoch.addingTimeInterval(seconds), processes: [.make(30, path: machine)])
  }

  @Test func `a machine that has just started is asked again until it has its disks open`() {
    let files = FilesInTurn(["/dev/null"], ["/dev/null", Self.docker])
    let linker = VirtualMachineLinker(files: files)

    let kinds = [0.03, 3, 6].map { linker.inducedLoad(in: look(after: $0)).map(\.kind) }

    #expect(
      kinds == [
        [.virtualMachine(tool: nil)], [.virtualMachine(tool: "Docker Desktop")],
        [.virtualMachine(tool: "Docker Desktop")],
      ])
    #expect(files.timesAsked == 2)
  }

  @Test func `a machine that has long been running is not asked over and over`() {
    let files = FilesInTurn(["/dev/null"])
    let linker = VirtualMachineLinker(files: files)

    for seconds in [600.0, 603, 606] {
      _ = linker.inducedLoad(in: look(after: seconds))
    }

    #expect(files.timesAsked == 1)
  }

  @Test func `other processes are not virtual machines`() {
    let files = DeclaredOpenFiles(byPID: [40: ["/x/com.docker.docker/Docker.raw"]])

    #expect(
      VirtualMachineLinker(files: files).inducedLoad(in: .of(.make(40, path: "/opt/bin/node")))
        .isEmpty)
  }
}
