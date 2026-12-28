/// Everything on the Mac that goes by one name, whoever it belongs to: `vite` in every Project and
/// every Session, or an application with what the system runs for it.
public struct ProgramShare: Sendable, Equatable {
  /// It stands for all parts of the program, so it names none.
  public let program: Program
  public var usage: ProcessUsage
  /// The memory its processes hold together.
  public var memoryBytes: UInt64

  public init(program: Program, usage: ProcessUsage = ProcessUsage(), memoryBytes: UInt64 = 0) {
    self.program = program
    self.usage = usage
    self.memoryBytes = memoryBytes
  }

  /// How much of a resource it takes, in the same units as a `LoadGroup`.
  public func amount(of resource: Resource) -> Double {
    switch resource {
    case .cpu: usage.cpuPercent
    case .memory: Double(memoryBytes)
    case .disk: usage.diskPerSecond
    }
  }
}

extension Collection<ProgramShare> {
  /// The programs that take the most of a resource, the heaviest first. One that takes nothing
  /// is not among them. Those that take the same have a fixed order.
  func heaviest(_ count: Int, by resource: Resource) -> [ProgramShare] {
    Array(
      filter { $0.amount(of: resource) > 0 }
        .sorted {
          ($1.amount(of: resource), $0.program.name) < ($0.amount(of: resource), $1.program.name)
        }
        .prefix(count))
  }
}
