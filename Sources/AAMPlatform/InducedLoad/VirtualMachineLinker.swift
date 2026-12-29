import AAMCore
import Foundation

/// A virtual machine runs in a helper process started by the system, or in a program of its tool.
///
/// The disk images it has open tell which tool it belongs to when several use that program, and with
/// Lima also which process of the tool holds it.
public final class VirtualMachineLinker: InducedLoadLinker {
  /// How long a process may take to open its files, in seconds. A machine took less than a tenth
  /// of a second, on a Mac that had time for it.
  private static let startingUp: TimeInterval = 10

  private let files: any OpenFileListing
  private let home: String
  private let images = OwnerCache<MachineImage>()
  /// The folder in which each process of Lima looks after a machine.
  private let folders = OwnerCache<String>()
  /// The process that macOS runs each machine for.
  private let fronts = OwnerCache<ProcessRecord.Key>()

  public init(
    files: any OpenFileListing = LibprocOpenFiles(),
    home: URL = FileManager.default.homeDirectoryForCurrentUser
  ) {
    self.files = files
    self.home = home.path
  }

  public func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
    let found = find(in: snapshot)
    return found.machines.map { machine in
      let process = machine.process
      let tool = machine.image?.tool.name
      let catalog = ProgramCatalog.standard
      // An application that nobody knows for its machines may bring along what they run in.
      let owner =
        tool
        ?? SystemPlaces.application(of: process.executablePath).map(catalog.name(ofApplication:))
      let program = owner.map { Program(name: $0, part: "virtual machine", recordedName: $0) }
      var load = InducedLoad(
        id: "virtual-machine:\(process.pid)",
        kind: .virtualMachine(tool: tool),
        title: owner.map { "Virtual machine of \($0)" } ?? catalog.program(of: process).name,
        program: program ?? catalog.program(of: process), processes: [process.key],
        holder: found.holders[process.pid]?.key, stopCommand: machine.image?.stopCommand)
      load.limaInstance = machine.image?.limaInstance
      return load
    }
  }

  public func parents(in snapshot: Snapshot) -> [Int32: Int32] {
    find(in: snapshot).holders.mapValues(\.pid)
  }

  // MARK: Finding them

  private struct Machine {
    let process: ProcessRecord
    /// Nil when nobody can tell whose it is.
    let image: MachineImage?
  }

  /// What a process has to do with virtual machines.
  private typealias Role = (process: ProcessRecord, program: VirtualMachineProgram)

  /// Every virtual machine, and what holds it by its identifier.
  private func find(
    in snapshot: Snapshot
  ) -> (machines: [Machine], holders: [Int32: ProcessRecord]) {
    // Most Macs have no more than a few of these, and everybody else is asked for nothing.
    let roles = snapshot.processes.compactMap { process in
      VirtualMachineProgram(process).map { Role(process, $0) }
    }
    var machines = machines(among: roles, in: snapshot)
    var holders = agents(for: machines, among: roles, in: snapshot)
      .merging(fronts(for: machines, among: roles, in: snapshot)) { agent, _ in agent }
    for (process, program) in roles {
      // The tool has only one machine. When the system runs that, this process looks after it.
      guard let tool = program.tool, tool.stopCommand != nil else { continue }
      let served = machines.filter { $0.image?.tool == tool && $0.process.key != process.key }
      guard !served.isEmpty else { continue }
      machines.removeAll { $0.process.key == process.key }
      for machine in served { holders[machine.process.pid] = process }
    }
    return (machines, holders)
  }

  /// Every process a machine runs in, with what the program or its files tell about it.
  private func machines(among roles: [Role], in snapshot: Snapshot) -> [Machine] {
    let machines = roles.filter { $0.program.role == .machine }
    let images = images.owners(
      of: machines.filter { $0.program.tool == nil }.map(\.process)
    ) { machine in
      let open = files.openFiles(of: machine.pid)
      return MachineImage(files: open, home: home)
        ?? files.firstMappedFile(of: machine.pid, where: MachineImage.isTelling)
        .flatMap { MachineImage(files: [$0], home: home) }
    } isFinal: {
      isSettled($0, in: snapshot)
    }
    return machines.map { process, program in
      Machine(
        process: process,
        image: program.tool.map(MachineImage.init(of:)) ?? images[process.key] ?? nil)
    }
  }

  /// The process of Lima that looks after each machine and ends with it. It writes its log into
  /// the folder of the machine.
  private func agents(
    for machines: [Machine], among roles: [Role], in snapshot: Snapshot
  ) -> [Int32: ProcessRecord] {
    // Most Macs have none of these machines, and then there is nobody to look for.
    guard machines.contains(where: { $0.image?.folder != nil }) else { return [:] }
    let agents = roles.map(\.process).filter {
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
    return machines.reduce(into: [:]) { holders, machine in
      holders[machine.process.pid] = machine.image?.folder.flatMap { agentByFolder[$0] }
    }
  }

  /// The process that each machine of macOS runs for. It was told which images the machine has, and
  /// that has them open. Some of them several machines can use.
  private func fronts(
    for machines: [Machine], among roles: [Role], in snapshot: Snapshot
  ) -> [Int32: ProcessRecord] {
    let running = roles.filter { $0.program.role == .front }
      .map { (process: $0.process, disks: MachineImage.disks(on: $0.process.arguments)) }
      .filter { !$0.disks.isEmpty }
    guard !running.isEmpty else { return [:] }
    let fronts = fronts.owners(of: machines.map(\.process)) { machine in
      let open = Set(files.openFiles(of: machine.pid))
      return running.first { open.isSuperset(of: $0.disks) }?.process.key
    } isFinal: {
      isSettled($0, in: snapshot)
    }
    return machines.reduce(into: [:]) { holders, machine in
      holders[machine.process.pid] =
        running.first { $0.process.key == fronts[machine.process.key] ?? nil }?.process
    }
  }

  /// Whether a process has had the time to open its files.
  private func isSettled(_ process: ProcessRecord, in snapshot: Snapshot) -> Bool {
    snapshot.takenAt.timeIntervalSince(process.startedAt) >= Self.startingUp
  }
}
