/// Processes that run because of work done somewhere else and are counted and shown as one
/// thing: one simulator, the web content of one application.
public struct InducedLoad: Sendable, Equatable, Identifiable {
  /// What the load is. It decides whether and how the load can be cleaned up.
  public enum Kind: Sendable, Hashable {
    /// A booted simulator, with the identifier of its device when that can be told.
    case simulator(device: String?)
    /// The pages of one application, by the application's identifier.
    case webContent(application: String)
    /// A virtual machine, with the name a person knows its tool by when that can be told.
    case virtualMachine(tool: String?)
  }

  public let id: String
  public let kind: Kind
  public let title: String
  /// The program a person has this load from. The system starts most of it, so its processes are
  /// called something nobody has heard of. All of them count as this program.
  public let program: Program
  public let processes: [ProcessRecord.Key]
  /// The process of its tool that a virtual machine runs for and ends with. The system may have
  /// started the machine, and then the process table does not tell. Nil when there is none, or none
  /// that is known.
  public let holder: ProcessRecord.Key?
  /// The command that stops this virtual machine the way its tool does, so that what works in it
  /// can finish. Nil for one of an application that has none, and when it is not sure which machine
  /// the command would stop. While its application runs, that is asked to quit instead.
  public let stopCommand: String?
  /// The instance in the disk path. Even one without a safe stop command can share a name.
  package var limaInstance: String?

  public init(
    id: String, kind: Kind, title: String, program: Program, processes: [ProcessRecord.Key],
    holder: ProcessRecord.Key? = nil, stopCommand: String? = nil
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.program = program
    self.processes = processes
    self.holder = holder
    self.stopCommand = stopCommand
  }
}

/// Finds one kind of induced load among the processes of a snapshot.
public protocol InducedLoadLinker: Sendable {
  func inducedLoad(in snapshot: Snapshot) -> [InducedLoad]

  /// The process that holds a part of the load, for each part of which that is known. The part
  /// hangs below it instead of what started it. Whoever looks needs this before anything else,
  /// so it has to be quick.
  func parents(in snapshot: Snapshot) -> [Int32: Int32]
}

extension InducedLoadLinker {
  public func parents(in snapshot: Snapshot) -> [Int32: Int32] { [:] }
}
