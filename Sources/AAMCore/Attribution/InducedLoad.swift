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
  /// The program a person has this load from. The system starts it, so its processes are called
  /// something nobody has heard of. All of them count as this program.
  public let program: Program
  public let processes: [ProcessRecord.Key]

  public init(
    id: String, kind: Kind, title: String, program: Program, processes: [ProcessRecord.Key]
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.program = program
    self.processes = processes
  }
}

/// Finds one kind of induced load among the processes of a snapshot.
public protocol InducedLoadLinker: Sendable {
  func inducedLoad(in snapshot: Snapshot) -> [InducedLoad]
}
