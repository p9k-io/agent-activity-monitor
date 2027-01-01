/// A tool a person has virtual machines from.
///
/// These and the programs below are the only lists of their kind. What a process is there for, which
/// of them are one load, whose a machine is, how it stops and whether it is Stale all go by them.
package struct VirtualMachineTool: Sendable, Equatable {
  /// What a person calls it. An application goes by the same name.
  package let name: String
  /// Whether it is an application, which stops its machines when a person quits it. All others are
  /// command line tools, and a machine of theirs belongs to whoever started it.
  var isApplication = false
  /// Whether there are containers in its machines.
  var isForContainers = true
  /// The command that stops everything of the tool, for one that never has more than one machine.
  package var stopCommand: String?

  package static let dockerDesktop = Self(name: "Docker Desktop", isApplication: true)
  /// It goes on without its application, and `orb` starts it without that.
  package static let orbStack = Self(
    name: "OrbStack", isApplication: true, stopCommand: "orb stop")
  /// It goes on without its application as well.
  package static let rancherDesktop = Self(
    name: "Rancher Desktop", isApplication: true, stopCommand: "rdctl shutdown")
  package static let utm = Self(name: "UTM", isApplication: true, isForContainers: false)
  package static let podman = Self(name: "Podman")
  package static let colima = Self(name: "Colima")
  package static let lima = Self(name: "Lima")
  /// Apple's own tool. It has a machine for every container.
  package static let container = Self(name: "container")

  private static let applications = [dockerDesktop, orbStack, rancherDesktop, utm]

  /// The tool with a name. One that is not in the list is as most of them are.
  static func named(_ name: String) -> Self {
    applications.first { $0.name == name } ?? Self(name: name)
  }
}

/// A program that runs virtual machines, or looks after them.
package struct VirtualMachineProgram: Sendable {
  /// What a process of the program has to do with a machine. When it ends, the machine does as well.
  package enum Role: Sendable {
    /// The machine runs in the process itself.
    case machine
    /// The process has a machine, which macOS runs in another one.
    case front
    /// It starts machines, keeps them alive or connects them.
    case keeper
  }

  package let role: Role
  /// The tool, for a program that only one has. Of the others the files of a machine tell.
  package var tool: VirtualMachineTool?
  /// Whether there are containers in its machines when nobody knows whose they are. Nil when
  /// nobody can tell that either.
  var isForContainers: Bool?
  /// Whether the command line asks for a machine, of a program that does other things as well.
  private var isAsked: (@Sendable (ArraySlice<String>) -> Bool)?

  /// By the name of the file.
  package static let programs: [String: Self] = [
    // macOS runs the machines of every tool in it that leaves this to macOS.
    "com.apple.Virtualization.VirtualMachine": Self(role: .machine),
    "krunkit": Self(role: .machine),
    // What Docker calls its own engine, and the one it had before that.
    "com.docker.sailor": Self(role: .machine, tool: .dockerDesktop),
    "com.docker.krun": Self(role: .machine, tool: .dockerDesktop),
    "OrbStack Helper": Self(role: .machine, tool: .orbStack) { $0.first == "vmgr" },
    // UTM has it load a part of QEMU. By this name that is a machine, and not one of its tools.
    "QEMULauncher": Self(role: .machine, tool: .utm) {
      $0.first.map { $0.lastComponent.hasSuffix("-softmmu") } ?? false
    },
    "vfkit": Self(role: .front),
    "limactl": Self(role: .keeper, isForContainers: true),
    "colima": Self(role: .keeper, isForContainers: true),
    "gvproxy": Self(role: .keeper, isForContainers: true),
    // These also fetch images and tell which there are, and then no machine runs in them.
    "tart": Self(role: .keeper, isAsked: isAskedToRun),
    "lume": Self(role: .keeper, isAsked: isAskedToRun),
  ]
  /// There is one for each kind of processor: `qemu-system-aarch64`. Android phones run in it, and
  /// whatever else a person likes to.
  private static let emulator = (
    prefix: "qemu-system-", program: Self(role: .machine, isForContainers: false)
  )

  private static let isAskedToRun: @Sendable (ArraySlice<String>) -> Bool = {
    $0.contains("run") || $0.contains("serve")
  }

  /// Nil for a process that has nothing to do with virtual machines, as nearly all have not.
  package init?(_ process: ProcessRecord) {
    guard let program = process.origin.virtualMachines else { return nil }
    self = program
  }

  /// - Parameters:
  ///   - path: The file it runs.
  ///   - arguments: The whole command line.
  init?(path: String, arguments: [String]) {
    let name = path.lastComponent.withoutPackaging
    let isEmulator = name.hasPrefix(Self.emulator.prefix)
    guard let program = isEmulator ? Self.emulator.program : Self.programs[name],
      program.isAsked?(arguments.dropFirst()) ?? true
    else { return nil }
    self = program
  }

  private init(
    role: Role, tool: VirtualMachineTool? = nil, isForContainers: Bool? = nil,
    isAsked: (@Sendable (ArraySlice<String>) -> Bool)? = nil
  ) {
    self.role = role
    self.tool = tool
    self.isForContainers = isForContainers
    self.isAsked = isAsked
  }
}
