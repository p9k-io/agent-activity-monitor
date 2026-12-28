import AAMCore
import Foundation

/// A virtual machine runs in a helper process started by the system. The disk images it has open
/// tell which tool it belongs to, and with Lima also which process of the tool holds it.
public final class VirtualMachineLinker: InducedLoadLinker {
  /// How long a process may take to open its files, in seconds. A machine took less than a tenth
  /// of a second, on a Mac that had time for it.
  private static let startingUp: TimeInterval = 10

  private let files: any OpenFileListing
  private let home: String
  private let images = OwnerCache<MachineImage>()
  /// The folder in which each process of Lima looks after a machine.
  private let folders = OwnerCache<String>()

  public init(
    files: any OpenFileListing = LibprocOpenFiles(),
    home: URL = FileManager.default.homeDirectoryForCurrentUser
  ) {
    self.files = files
    self.home = home.path
  }

  public func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
    let machines = machines(in: snapshot)
    let holders = holders(of: machines, in: snapshot)
    return machines.map { machine, image in
      InducedLoad(
        id: "virtual-machine:\(machine.pid)",
        kind: .virtualMachine(tool: image?.tool),
        title: image.map { "Virtual machine of \($0.tool)" } ?? "Virtual machine",
        program: image.map {
          Program(name: $0.tool, part: "virtual machine", recordedName: $0.tool)
        } ?? Program(name: "Virtual machine", recordedName: "Virtual machine"),
        processes: [machine.key], holder: holders[machine.pid]?.key,
        stopCommand: image?.stopCommand)
    }
  }

  public func parents(in snapshot: Snapshot) -> [Int32: Int32] {
    holders(of: machines(in: snapshot), in: snapshot).mapValues(\.pid)
  }

  /// Every virtual machine, with what its files tell about it.
  private func machines(in snapshot: Snapshot) -> [(machine: ProcessRecord, image: MachineImage?)] {
    let machines = snapshot.processes.filter {
      $0.name == "com.apple.Virtualization.VirtualMachine"
    }
    let images = images.owners(of: machines) { machine in
      let open = files.openFiles(of: machine.pid)
      return MachineImage(files: open, home: home)
        ?? files.firstMappedFile(of: machine.pid, where: MachineImage.isTelling)
        .flatMap { MachineImage(files: [$0], home: home) }
    } isFinal: {
      isSettled($0, in: snapshot)
    }
    return machines.map { ($0, images[$0.key] ?? nil) }
  }

  /// The process of Lima that looks after each machine and ends with it. It writes its log into
  /// the folder of the machine.
  private func holders(
    of machines: [(machine: ProcessRecord, image: MachineImage?)], in snapshot: Snapshot
  ) -> [Int32: ProcessRecord] {
    // Most Macs have none of these machines, and then there is nobody to look for.
    guard machines.contains(where: { $0.image?.folder != nil }) else { return [:] }
    let agents = snapshot.processes.filter {
      $0.name == "limactl" && $0.arguments.contains("hostagent")
    }
    let folders = folders.owners(of: agents) { agent in
      files.openFiles(of: agent.pid).lazy.map(MachineImage.split)
        .first { $0.name == "ha.stdout.log" }?.folder
    } isFinal: {
      isSettled($0, in: snapshot)
    }
    let agentByFolder = Dictionary(
      agents.compactMap { agent in (folders[agent.key] ?? nil).map { ($0, agent) } },
      uniquingKeysWith: { first, _ in first })
    return machines.reduce(into: [:]) { holders, found in
      holders[found.machine.pid] = found.image?.folder.flatMap { agentByFolder[$0] }
    }
  }

  /// Whether a process has had the time to open its files.
  private func isSettled(_ process: ProcessRecord, in snapshot: Snapshot) -> Bool {
    snapshot.takenAt.timeIntervalSince(process.startedAt) >= Self.startingUp
  }
}
