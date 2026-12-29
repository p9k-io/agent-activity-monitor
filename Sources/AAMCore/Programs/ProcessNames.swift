/// What processes are called, with those the system runs for an application.
public struct ProcessNames: Sendable {
  private let loadOf: [ProcessRecord.Key: InducedLoad]
  let catalog: ProgramCatalog

  public init(inducedLoad: [InducedLoad], catalog: ProgramCatalog = .standard) {
    loadOf = Dictionary(
      inducedLoad.flatMap { load in load.processes.map { ($0, load) } },
      uniquingKeysWith: { first, _ in first })
    self.catalog = catalog
  }

  func load(of process: ProcessRecord) -> InducedLoad? { loadOf[process.key] }

  /// The program that has to answer for a process.
  func program(countedFor process: ProcessRecord) -> Program {
    load(of: process)?.program ?? catalog.program(of: process)
  }

  /// What the process itself is called. A virtual machine or a page has no name a person knows
  /// but that of its application. Inside a simulator every process has its own.
  public func program(of process: ProcessRecord) -> Program {
    if let load = load(of: process) {
      if case .simulator = load.kind { return catalog.program(of: process) }
      return load.program
    }
    return catalog.program(of: process)
  }
}
