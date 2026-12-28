import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Lima starts a virtual machine through the system, so in the process table nothing connects the
/// two. What they have in common is the folder of the machine.
struct VirtualMachineHolderTests {
  static let home = URL(filePath: "/Users/dev")
  static let colima = "/Users/dev/.colima/_lima/colima"
  static let web = "/Users/dev/.lima/web"

  static func machine(_ pid: Int32) -> ProcessRecord {
    .make(
      pid,
      path: "/System/Library/Frameworks/Virtualization.framework/XPCServices/"
        + "com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/"
        + "com.apple.Virtualization.VirtualMachine")
  }

  /// The process of Lima that looks after a machine for as long as it runs.
  static func hostagent(_ pid: Int32, startedAfter seconds: TimeInterval = 0) -> ProcessRecord {
    .make(
      pid, path: "/opt/homebrew/bin/limactl",
      arguments: ["limactl", "hostagent", "--pidfile", "ha.pid", "example"],
      startedAfter: seconds)
  }

  static func linker(_ open: [Int32: [String]]) -> VirtualMachineLinker {
    VirtualMachineLinker(files: DeclaredOpenFiles(byPID: open), home: home)
  }

  @Test func `a machine is held by the process of Lima that works in the same folder`() {
    let linker = Self.linker([
      30: ["\(Self.colima)/diffdisk", "\(Self.colima)/cidata.iso"],
      31: ["\(Self.web)/cidata.iso"],
      40: ["/dev/null", "\(Self.web)/ha.stdout.log"],
      41: ["/dev/null", "\(Self.colima)/ha.stdout.log"],
    ])
    let snapshot = Snapshot.of(
      Self.machine(30), Self.machine(31), Self.hostagent(40), Self.hostagent(41))

    #expect(linker.parents(in: snapshot) == [30: 41, 31: 40])
    #expect(
      linker.inducedLoad(in: snapshot).map(\.holder)
        == [Self.hostagent(41).key, Self.hostagent(40).key])
  }

  /// A process that has something to do with the folder of the machine, and does not hold it.
  static let others: [(who: String, process: ProcessRecord, files: [String])] = [
    ("the one of another machine", hostagent(40), ["\(web)/ha.stdout.log"]),
    ("one that has not opened its log", hostagent(40), ["\(colima)/ha.pid"]),
    (
      "a command that waits for the machine",
      .make(40, path: "/opt/homebrew/bin/limactl", arguments: ["limactl", "shell", "colima"]),
      ["\(colima)/ha.stdout.log"]
    ),
    (
      "a person who searches the log",
      .make(40, path: "/usr/bin/grep", arguments: ["grep", "hostagent", "ha.stdout.log"]),
      ["\(colima)/ha.stdout.log"]
    ),
  ]

  @Test(arguments: others)
  func `nobody else holds a machine`(
    who: String, process: ProcessRecord, files: [String]
  ) {
    let linker = Self.linker([30: ["\(Self.colima)/cidata.iso"], 40: files])
    let snapshot = Snapshot.of(Self.machine(30), process)

    #expect(linker.parents(in: snapshot) == [:])
    #expect(linker.inducedLoad(in: snapshot).map(\.holder) == [nil])
  }

  @Test func `a machine has no holder any more when that has ended`() {
    let linker = Self.linker([
      30: ["\(Self.colima)/cidata.iso"], 40: ["\(Self.colima)/ha.stdout.log"],
    ])
    _ = linker.parents(in: .of(Self.machine(30), Self.hostagent(40)))
    let after = Snapshot.of(Self.machine(30))

    #expect(linker.parents(in: after) == [:])
    #expect(linker.inducedLoad(in: after).map(\.holder) == [nil])
  }

  @Test func `who holds a machine is looked up once`() {
    let files = CountingFiles(open: [
      30: ["\(Self.colima)/cidata.iso"], 40: ["\(Self.colima)/ha.stdout.log"],
    ])
    let linker = VirtualMachineLinker(files: files, home: Self.home)
    let snapshot = Snapshot.of(Self.machine(30), Self.hostagent(40))

    #expect(linker.parents(in: snapshot) == [30: 40])
    let asked = files.timesAsked
    _ = linker.inducedLoad(in: snapshot)
    _ = linker.parents(in: snapshot)

    #expect(files.timesAsked == asked)
  }

  @Test func `nobody is looked for when no machine is one of Lima`() {
    let docker = "/Users/dev/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
    let files = CountingFiles(open: [30: [docker], 40: ["\(Self.colima)/ha.stdout.log"]])
    let linker = VirtualMachineLinker(files: files, home: Self.home)

    #expect(linker.parents(in: .of(Self.machine(30), Self.hostagent(40))) == [:])
    // Only the machine was asked.
    #expect(files.timesAsked == 1)
  }

  @Test func `one that has just started is asked again until it has its log open`() {
    let files = FilesInTurn(
      [30: ["\(Self.colima)/cidata.iso"]],
      [30: ["\(Self.colima)/cidata.iso"], 40: ["\(Self.colima)/ha.stdout.log"]])
    let linker = VirtualMachineLinker(files: files, home: Self.home)
    func look(after seconds: TimeInterval) -> Snapshot {
      Snapshot(
        takenAt: epoch.addingTimeInterval(seconds),
        processes: [Self.machine(30), Self.hostagent(40)])
    }

    #expect(linker.parents(in: look(after: 1)) == [:])
    files.goOn()
    #expect(linker.parents(in: look(after: 4)) == [30: 40])
  }

  // MARK: Stopping it properly

  static let podman = "/Users/dev/.local/share/containers/podman/machine/applehv"

  static let commands: [(file: String, command: String)] = [
    ("\(colima)/cidata.iso", "colima stop"),
    ("/Users/dev/.colima/_lima/colima-builds/cidata.iso", "colima stop --profile 'builds'"),
    ("\(web)/cidata.iso", "limactl stop 'web'"),
    // In a folder of a person's own the tool has to be told where that is.
    (
      "/private/tmp/example/_lima/colima/cidata.iso",
      "COLIMA_HOME='/private/tmp/example' colima stop"
    ),
    (
      "/private/tmp/example/_lima/colima-builds/cidata.iso",
      "COLIMA_HOME='/private/tmp/example' colima stop --profile 'builds'"
    ),
    ("/Volumes/Machines/ubuntu/cidata.iso", "LIMA_HOME='/Volumes/Machines' limactl stop 'ubuntu'"),
    // Colima knows its machines by the folder they are in, and stops no others.
    ("/Users/dev/.lima/colima/cidata.iso", "limactl stop 'colima'"),
    ("/Volumes/Machines/colima/cidata.iso", "LIMA_HOME='/Volumes/Machines' limactl stop 'colima'"),
    (
      "/Users/dev/.colima/_lima/web/cidata.iso",
      "LIMA_HOME='/Users/dev/.colima/_lima' limactl stop 'web'"
    ),
    (
      "\(podman)/podman-machine-default-arm64.raw", "podman machine stop 'podman-machine-default'"
    ),
    // A person sees one character in the end of the folder and the slash. The folder ends there.
    (
      "/Volumes/a\u{D4E}/web/cidata.iso", "LIMA_HOME='/Volumes/a\u{D4E}' limactl stop 'web'"
    ),
  ]

  @Test(arguments: commands)
  func `a machine says how its tool stops this one and no other`(file: String, command: String) {
    let load = Self.linker([30: [file]]).inducedLoad(in: .of(Self.machine(30)))

    #expect(load.map(\.stopCommand) == [command])
  }

  @Test func `the image of a machine of Podman is found among its other files`() {
    let load = Self.linker([
      30: [
        "/Users/dev/work/example-arm64.raw", "\(Self.podman)/efi-bl-builds",
        "\(Self.podman)/builds-arm64.raw",
      ]
    ]).inducedLoad(in: .of(Self.machine(30)))

    #expect(load.map(\.stopCommand) == ["podman machine stop 'builds'"])
  }

  @Test(arguments: [
    // They are applications, and a person quits them.
    "/Users/dev/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw",
    "/Users/dev/Library/Group Containers/HUAQ24HBR6.dev.orbstack/OrbStack/data.img",
    "/Users/dev/Library/Containers/com.utmapp.UTM/Data/Documents/x.utm/Data/disk.img",
    // Without the name another machine of Podman would stop.
    "\(podman)/machine.raw",
    "/Volumes/Machines/disk.raw",
    // In a terminal it would not look like what it is.
    "/Volumes/Machines/web\u{1b}[2K/cidata.iso", "/Volumes/a\nb/_lima/colima/cidata.iso",
    // Each shell has its own idea of what these do between two quotation marks.
    "/Volumes/It's here/_lima/colima/cidata.iso", "/Volumes/a!b/web/cidata.iso",
    "/Users/dev/.lima/web!#:0:s,limactl,',/cidata.iso",
    // No tool calls a machine like that. It would be an option, or nothing, and then the command
    // is about the machine that is there by default.
    "/Users/dev/.lima/-f/cidata.iso", "/Users/dev/.lima/a b/cidata.iso",
    "/Users/dev/.lima/žlutý/cidata.iso", "/Users/dev/.colima/_lima/colima-/cidata.iso",
    "/Users/dev/.colima/_lima/colima--f/cidata.iso", "\(podman)/-arm64.raw",
    // By these Colima means its first machine, and the one in the folder `colima-web`.
    "/Users/dev/.colima/_lima/colima-default/cidata.iso",
    "/Users/dev/.colima/_lima/colima-colima/cidata.iso",
    "/Users/dev/.colima/_lima/colima-colima-web/cidata.iso",
    "\(podman)/--all-arm64.raw",
  ])
  func `there is no command where it could be the wrong one`(file: String) {
    let load = Self.linker([30: [file]]).inducedLoad(in: .of(Self.machine(30)))

    #expect(load.map(\.stopCommand) == [nil])
  }
}

/// Says that these files are open, and later that those are.
private final class FilesInTurn: OpenFileListing, @unchecked Sendable {
  private let lock = NSLock()
  private var lists: [[Int32: [String]]]

  init(_ lists: [Int32: [String]]...) {
    self.lists = lists
  }

  func goOn() {
    lock.withLock { _ = lists.removeFirst() }
  }

  func openFiles(of pid: Int32) -> [String] {
    lock.withLock { lists[0][pid] ?? [] }
  }

  func firstMappedFile(of pid: Int32, where matches: (String) -> Bool) -> String? { nil }
}
