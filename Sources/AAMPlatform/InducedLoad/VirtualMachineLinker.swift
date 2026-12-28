import AAMCore
import Foundation

/// A virtual machine runs in a helper process started by the system. The disk images it has open
/// tell which tool it belongs to.
public final class VirtualMachineLinker: InducedLoadLinker {
  /// Text in the path of a disk image, and the tool it gives away, by the name a person knows it
  /// by.
  private static let tools: [(text: String, name: String)] = [
    ("com.docker.docker", "Docker Desktop"),
    ("/containers/podman/", "Podman"),
    ("/OrbStack/", "OrbStack"),
    ("/com.utmapp.UTM/", "UTM"),
  ]
  /// How long a machine may take to open its disks, in seconds. It took less than a tenth of a
  /// second, on a Mac that had time for it.
  private static let startingUp: TimeInterval = 10

  private let files: any OpenFileListing
  private let cache = OwnerCache()

  public init(files: any OpenFileListing = LibprocOpenFiles()) {
    self.files = files
  }

  public func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
    let machines = snapshot.processes.filter {
      $0.name == "com.apple.Virtualization.VirtualMachine"
    }
    let tools = cache.owners(of: machines) { machine in
      files.firstFile(of: machine.pid) { Self.tool(in: $0) != nil }.flatMap(Self.tool)
    } isFinal: { machine in
      snapshot.takenAt.timeIntervalSince(machine.startedAt) >= Self.startingUp
    }
    return machines.map { machine in
      let tool = tools[machine.key] ?? nil
      return InducedLoad(
        id: "virtual-machine:\(machine.pid)",
        kind: .virtualMachine(tool: tool),
        title: tool.map { "Virtual machine of \($0)" } ?? "Virtual machine",
        program: tool.map { Program(name: $0, part: "virtual machine", recordedName: $0) }
          ?? Program(name: "Virtual machine", recordedName: "Virtual machine"),
        processes: [machine.key])
    }
  }

  /// The tool a file gives away. The first file that does decides, because a machine opens its own
  /// disks before anything a person shares with it.
  private static func tool(in path: String) -> String? {
    tools.first { path.contains($0.text) }?.name ?? toolOfLima(in: path)
  }

  /// Lima, or Colima, which has its machines from Lima.
  ///
  /// People keep these machines wherever they like, so the place says nothing. But each has an
  /// image called `cidata.iso` to start with, in a folder of its own, and Colima calls that folder
  /// `colima`, or `colima-<profile>`.
  private static func toolOfLima(in path: String) -> String? {
    let parts = path.split(separator: "/")
    guard parts.last == "cidata.iso", let folder = parts.dropLast().last else { return nil }
    return folder == "colima" || folder.hasPrefix("colima-") ? "Colima" : "Lima"
  }
}
