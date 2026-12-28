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
  ]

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
