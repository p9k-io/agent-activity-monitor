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

  /// What Podman runs its machines in on a Mac unless it is told otherwise, and Lima when it is.
  static func krunkit(_ pid: Int32, parent: Int32 = 1) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/podman/bin/krunkit", arguments: ["krunkit", "--cpus", "4"])
  }

  /// What Lima and Podman used before, and still do for another kind of processor.
  static func qemu(_ pid: Int32, parent: Int32 = 1) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/homebrew/bin/qemu-system-aarch64",
      arguments: ["qemu-system-aarch64", "-m", "4096"])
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

  @Test func `the machine of Rancher Desktop is held by the Lima in there`() {
    let agent = ProcessRecord.make(
      40, path: "/Applications/Rancher Desktop.app/Contents/Resources/darwin/lima/bin/limactl",
      arguments: ["limactl", "hostagent", "--pidfile", "ha.pid", "0"])
    let folder = VirtualMachineLinkerTests.rancher + "/0"
    let linker = Self.linker([
      30: ["\(folder)/diffdisk", "\(folder)/cidata.iso"], 40: ["\(folder)/ha.stdout.log"],
    ])

    let loads = linker.inducedLoad(in: .of(Self.machine(30), agent))

    #expect(loads.map(\.kind) == [.virtualMachine(tool: "Rancher Desktop")])
    #expect(loads.map(\.holder) == [agent.key])
  }

  @Test(arguments: [krunkit(30, parent: 40), qemu(30, parent: 40)])
  func `a machine that Lima has started itself is held in the same way`(machine: ProcessRecord) {
    let linker = Self.linker([
      30: ["\(Self.web)/disk", "\(Self.web)/cidata.iso"], 40: ["\(Self.web)/ha.stdout.log"],
    ])
    let snapshot = Snapshot.of(machine, Self.hostagent(40))

    #expect(linker.parents(in: snapshot) == [30: 40])
    let load = linker.inducedLoad(in: snapshot)
    #expect(load.map(\.kind) == [.virtualMachine(tool: "Lima")])
    #expect(load.map(\.holder) == [Self.hostagent(40).key])
  }

  /// What Podman ran its machines in before. macOS has the machine of that, and nothing but the
  /// images tells which one.
  static func vfkit(_ pid: Int32, _ images: String...) -> ProcessRecord {
    let network = "virtio-net,type=unixgram,path=/tmp/podman/gvproxy.sock"
    return .make(
      pid, path: "/opt/podman/bin/vfkit",
      arguments: ["vfkit", "--cpus", "4"]
        + ([network] + images).flatMap { ["--device", $0] })
  }

  static let shared = "/Users/dev/work/tools.iso"

  @Test func `a machine that macOS runs for vfkit is held by the one that names its images`() {
    let files = CountingFiles(open: [
      30: ["/dev/null", "\(Self.podman)/web-arm64.raw", Self.shared],
      31: ["\(Self.podman)/builds-arm64.raw", Self.shared],
    ])
    let linker = VirtualMachineLinker(files: files, home: Self.home)
    let snapshot = Snapshot.of(
      Self.machine(30), Self.machine(31),
      Self.vfkit(
        40, "usb-mass-storage,path=\(Self.shared),readonly",
        "virtio-blk,path=\(Self.podman)/builds-arm64.raw,deviceId=example"),
      Self.vfkit(
        41, "nvme,path=\(Self.podman)/web-arm64.raw",
        "usb-mass-storage,path=\(Self.shared),readonly"))

    #expect(linker.parents(in: snapshot) == [30: 41, 31: 40])
    let asked = files.timesAsked
    let loads = linker.inducedLoad(in: snapshot)
    #expect(loads.map(\.holder?.pid) == [41, 40])
    #expect(loads.map(\.processes) == [[Self.machine(30).key], [Self.machine(31).key]])
    #expect(
      loads.map(\.stopCommand) == ["podman machine stop 'web'", "podman machine stop 'builds'"])
    // That is looked up once as well.
    #expect(files.timesAsked == asked)
  }

  @Test(arguments: [
    // Another disk that both have open says nothing.
    vfkit(40, "virtio-blk,path=\(podman)/other-arm64.raw", "nvme,path=\(shared)"),
    // It may start from the network, and names no image at all.
    vfkit(40),
    // A person looks at it.
    .make(40, path: "/usr/bin/less", arguments: ["less", "virtio-blk,path=\(shared)"]),
  ])
  func `nobody but the vfkit of all its images holds a machine`(process: ProcessRecord) {
    let linker = Self.linker([30: ["\(Self.podman)/web-arm64.raw", Self.shared]])

    #expect(linker.parents(in: .of(Self.machine(30), process)) == [:])
  }

  @Test func `the image that vfkit was given in one word with its option is found as well`() {
    let vfkit = ProcessRecord.make(
      40, path: "/opt/bin/vfkit", arguments: ["vfkit", "--device=virtio-blk,path=\(Self.shared)"])

    #expect(
      Self.linker([30: [Self.shared]]).parents(in: .of(Self.machine(30), vfkit)) == [30: 40])
  }

  @Test(arguments: ["virtio-blk", "nvme", "usb-mass-storage"])
  func `a machine has no vfkit any more when that has ended`(disk: String) {
    let linker = Self.linker([30: [Self.shared]])
    let vfkit = Self.vfkit(40, "\(disk),path=\(Self.shared)")

    #expect(linker.parents(in: .of(Self.machine(30), vfkit)) == [30: 40])
    let other = Self.vfkit(41, "virtio-blk,path=/Users/dev/work/other.raw")
    #expect(linker.parents(in: .of(Self.machine(30), other)) == [:])
  }

  /// Until then nobody can tell which of them it is there for.
  @Test func `a machine that has just started is asked again until it has its images open`() {
    let image = "\(Self.podman)/web-arm64.raw"
    let files = FilesInTurn([30: ["/dev/null"]], [30: ["/dev/null", image]])
    let linker = VirtualMachineLinker(files: files, home: Self.home)
    func look(after seconds: TimeInterval) -> Snapshot {
      Snapshot(
        takenAt: epoch.addingTimeInterval(seconds),
        processes: [Self.machine(30), Self.vfkit(40, "virtio-blk,path=\(image)")])
    }

    #expect(linker.parents(in: look(after: 1)) == [:])
    files.goOn()
    #expect(linker.parents(in: look(after: 4)) == [30: 40])
  }

  /// That one starts and stops the machine, whatever it runs in.
  @Test func `the process of Lima holds its machine also when vfkit has that`() {
    let image = "\(Self.web)/cidata.iso"
    let linker = Self.linker([30: [image], 40: ["\(Self.web)/ha.stdout.log"]])
    let vfkit = Self.vfkit(41, "virtio-blk,path=\(image)")

    #expect(linker.parents(in: .of(Self.machine(30), Self.hostagent(40), vfkit)) == [30: 40])
  }

  /// Docker Desktop can have one in its own engine and more that macOS runs.
  @Test func `of a tool that can have several machines none looks after another`() {
    let engine = ProcessRecord.make(
      31, path: VirtualMachineLinkerTests.bundle + "MacOS/com.docker.krun")
    let linker = Self.linker([30: [VirtualMachineLinkerTests.docker]])

    let loads = linker.inducedLoad(in: .of(Self.machine(30), engine))

    #expect(loads.map(\.processes) == [[Self.machine(30).key], [engine.key]])
    #expect(
      loads.map(\.kind) == Array(repeating: .virtualMachine(tool: "Docker Desktop"), count: 2))
    #expect(loads.map(\.holder) == [nil, nil])
  }

  static let orbStackImage =
    "/Users/dev/Library/Group Containers/HUAQ24HBR6.dev.orbstack/OrbStack/data.img"

  /// OrbStack has only one machine. When macOS runs that, its own program looks after it.
  @Test func `the machine of OrbStack is one, whichever process it runs in`() {
    let vmgr = VirtualMachineLinkerTests.vmgr
    let machine = Self.machine(31)
    let linker = Self.linker([31: [Self.orbStackImage]])

    #expect(linker.parents(in: .of(vmgr)) == [:])
    #expect(linker.parents(in: .of(vmgr, machine)) == [31: 30])
    let loads = linker.inducedLoad(in: .of(vmgr, machine))
    #expect(loads.map(\.processes) == [[machine.key]])
    #expect(loads.map(\.holder) == [vmgr.key])
    #expect(loads.map(\.stopCommand) == ["orb stop"])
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

  /// Apple's own tool has a machine for every container.
  static let apple = "/Users/dev/Library/Application Support/com.apple.container"

  static let commands: [(file: String, command: String)] = [
    ("\(colima)/cidata.iso", "COLIMA_HOME='/Users/dev/.colima' colima stop"),
    (
      "/Users/dev/.colima/_lima/colima-builds/cidata.iso",
      "COLIMA_HOME='/Users/dev/.colima' colima stop --profile 'builds'"
    ),
    ("\(web)/cidata.iso", "LIMA_HOME='/Users/dev/.lima' limactl stop 'web'"),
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
    ("/Users/dev/.lima/colima/cidata.iso", "LIMA_HOME='/Users/dev/.lima' limactl stop 'colima'"),
    ("/Volumes/Machines/colima/cidata.iso", "LIMA_HOME='/Volumes/Machines' limactl stop 'colima'"),
    (
      "/Users/dev/.colima/_lima/web/cidata.iso",
      "LIMA_HOME='/Users/dev/.colima/_lima' limactl stop 'web'"
    ),
    (
      "\(podman)/podman-machine-default-arm64.raw", "podman machine stop 'podman-machine-default'"
    ),
    ("\(podman)/web-amd64.raw", "podman machine stop 'web'"),
    // With QEMU the image is called after the file it came from as well. This one is not.
    ("\(podman)/web_ovmf_vars.fd", "podman machine stop 'web'"),
    ("\(apple)/containers/web/rootfs.ext4", "container stop 'web'"),
    // These go on without their applications, and each of them has only one.
    (orbStackImage, "orb stop"),
    ("\(VirtualMachineLinkerTests.rancher)/0/cidata.iso", "rdctl shutdown"),
    (
      "\(VirtualMachineLinkerTests.rancher)/web/cidata.iso",
      "LIMA_HOME='\(VirtualMachineLinkerTests.rancher)' limactl stop 'web'"
    ),
    // A person sees one character in the end of the folder and the slash. The folder ends there.
    (
      "/Volumes/a\u{D4E}/web/cidata.iso", "LIMA_HOME='/Volumes/a\u{D4E}' limactl stop 'web'"
    ),
  ]

  @Test(arguments: [
    (".lima", "web", "LIMA_HOME", "limactl stop 'web'"),
    (".colima", "_lima/colima-web", "COLIMA_HOME", "colima stop --profile 'web'"),
  ])
  func `two machines with the same name each specify their own home`(
    folder: String, instance: String, variable: String, command: String
  ) {
    let homes = ["/Users/dev/\(folder)", "/work/lab"]
    let linker = Self.linker([
      30: ["\(homes[0])/\(instance)/cidata.iso"], 31: ["\(homes[1])/\(instance)/cidata.iso"],
      40: ["\(homes[0])/\(instance)/ha.stdout.log"], 41: ["\(homes[1])/\(instance)/ha.stdout.log"],
    ])
    let loads = linker.inducedLoad(
      in: .of(Self.machine(30), Self.machine(31), Self.hostagent(40), Self.hostagent(41)))
    #expect(loads.map(\.holder) == [Self.hostagent(40).key, Self.hostagent(41).key])
    #expect(loads.map(\.stopCommand) == homes.map { "\(variable)='\($0)' \(command)" })
  }

  @Test(arguments: commands)
  func `a machine says how its tool stops this one and no other`(file: String, command: String) {
    for machine in [Self.machine(30), Self.krunkit(30), Self.qemu(30)] {
      let load = Self.linker([30: [file]]).inducedLoad(in: .of(machine))

      #expect(load.map(\.stopCommand) == [command], "\(machine.name)")
    }
  }

  @Test func `a second Lima home still makes a shell ambiguous when its path cannot be quoted`() {
    let shell = ProcessRecord.make(
      50, path: "/opt/bin/limactl", arguments: ["limactl", "shell", "web"])
    let linker = Self.linker([
      30: ["\(Self.web)/cidata.iso"], 31: ["/work/lab!/web/cidata.iso"],
    ])
    for duplicate in [false, true] {
      let snapshot =
        duplicate
        ? Snapshot.of(Self.machine(30), Self.machine(31), shell)
        : Snapshot.of(Self.machine(30), shell)
      let loads = linker.inducedLoad(in: snapshot)
      let reading = Reading(
        snapshot: snapshot, sessions: [],
        inventory: Inventory(
          takenAt: snapshot.takenAt, projects: [], unattributed: snapshot.processes))
      let profiler = ProcessProfiler(
        reading: reading, usage: Usage([:]), memory: .empty, findings: [],
        facts: MachineFacts(inducedLoad: loads),
        planner: CleanupPlanner(ownUser: 501, protected: []),
        now: snapshot.takenAt)
      #expect(profiler.profile(of: 30)?.commands.count == (duplicate ? 0 : 1))
    }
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

  @Test func `a container is told by its own disk and not by one it uses`() {
    let load = Self.linker([
      30: [
        "\(Self.apple)/volumes/data/volume.img", "\(Self.apple)/containers/web/initfs.ext4",
        "\(Self.apple)/containers/web/rootfs.ext4",
      ]
    ]).inducedLoad(in: .of(Self.machine(30)))

    #expect(load.map(\.kind) == [.virtualMachine(tool: "container")])
    #expect(load.map(\.stopCommand) == ["container stop 'web'"])
  }

  @Test(arguments: [
    // They are applications, and a person quits them.
    "/Users/dev/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw",
    "/Users/dev/Library/Containers/com.utmapp.UTM/Data/Documents/x.utm/Data/disk.img",
    // Without the name another machine of Podman would stop.
    "\(podman)/machine.raw", "\(podman)/web_fedora-coreos-39.qcow2",
    "/Volumes/Machines/disk.raw",
    // Rancher Desktop would stop the one in the home folder.
    "/Volumes/Machines/rancher-desktop/lima/0/cidata.iso",
    // Nor does Apple's tool look anywhere else, and it has machines that are no containers.
    "/Volumes/Machines/com.apple.container/containers/web/rootfs.ext4",
    "\(apple)/machines/web/rootfs.ext4", "\(apple)/volumes/web/volume.img",
    // Any container can have a file like this one shared with it.
    "\(apple)/containers/web/notes.txt",
    // A terminal can have another working directory.
    "relative/web/cidata.iso", "relative/_lima/colima-web/cidata.iso",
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
    "\(podman)/--all-arm64.raw", "\(podman)/_ovmf_vars.fd", "\(podman)/-f_ovmf_vars.fd",
    "\(apple)/containers/--all/rootfs.ext4",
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
