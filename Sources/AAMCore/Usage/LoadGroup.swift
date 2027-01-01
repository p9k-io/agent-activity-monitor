/// What a Mac can run short of.
public enum Resource: String, Sendable, CaseIterable {
  case cpu
  case memory
  /// What is read from the disk and what is written to it, together.
  case disk
}

/// Processes a person takes for one thing, with what they use and hold together.
///
/// Every process is in exactly one group. One that uses enough CPU to heat the Mac is a Culprit.
public struct LoadGroup: Sendable, Equatable, Identifiable {
  /// What the group is. It decides whether and how the group can be cleaned up.
  public enum Kind: Sendable, Hashable {
    case session(SessionID)
    /// A server of a Harness, with what it runs for nobody in particular.
    case engine(HarnessID)
    case application
    /// A program that is not an application, such as a command line tool or a script.
    case program
    /// A booted simulator with everything in it, by the identifier of its device when that can be
    /// told.
    case simulator(device: String?)
    /// The pages of one application, by the application's identifier.
    case pages(application: String)
    /// A virtual machine, by the name a person knows its tool by when that can be told.
    case virtualMachine(tool: String?)
  }

  /// A process that holds far more memory than when it had settled.
  public struct Growth: Sendable, Equatable {
    public let program: Program
    public let memory: MemoryGrowth

    public init(program: Program, memory: MemoryGrowth) {
      self.program = program
      self.memory = memory
    }
  }

  public let id: String
  public let title: String
  public let kind: Kind
  /// Nil for what belongs to no Project, and for an engine.
  public let project: Project?
  /// In percent of one core, so a group using four cores fully reads 400.
  public let cpuPercent: Double
  /// The memory its processes hold together.
  public let memoryBytes: UInt64
  /// Bytes read from the disk.
  public let readPerSecond: Double
  /// Bytes written to the disk.
  public let writtenPerSecond: Double
  public let processes: [ProcessRecord.Key]
  /// The process in it that has grown the most, when one has.
  public let growth: Growth?
  /// Whether it is a Session without a window, which nobody can end as a whole.
  public let isWindowless: Bool

  public init(
    id: String, title: String, kind: Kind, project: Project?, cpuPercent: Double,
    memoryBytes: UInt64, readPerSecond: Double = 0, writtenPerSecond: Double = 0,
    processes: [ProcessRecord.Key], growth: Growth? = nil, isWindowless: Bool = false
  ) {
    self.id = id
    self.title = title
    self.kind = kind
    self.project = project
    self.cpuPercent = cpuPercent
    self.memoryBytes = memoryBytes
    self.readPerSecond = readPerSecond
    self.writtenPerSecond = writtenPerSecond
    self.processes = processes
    self.growth = growth
    self.isWindowless = isWindowless
  }

  /// How much of a resource it takes: percent of one core, bytes, or bytes a second.
  public func amount(of resource: Resource) -> Double {
    switch resource {
    case .cpu: cpuPercent
    case .memory: Double(memoryBytes)
    case .disk: readPerSecond + writtenPerSecond
    }
  }
}

extension Sequence<LoadGroup> {
  /// The groups from the one that takes the most of a resource. Those that take the same have a
  /// fixed order, so that they do not jump about from one look to the next.
  public func sorted(by resource: Resource) -> [LoadGroup] {
    sorted {
      ($1.amount(of: resource), $0.title, $0.id) < ($0.amount(of: resource), $1.title, $1.id)
    }
  }
}

extension MachineLoad {
  /// How much of a resource the whole Mac takes, in the same units as a group. For memory that is
  /// what programs and the system hold, because the memory of a group is counted like that.
  public func amount(of resource: Resource) -> Double {
    switch resource {
    case .cpu: cpuPercent * Double(cores)
    case .memory: Double(memory.held)
    case .disk: readPerSecond + writtenPerSecond
    }
  }

  /// What of it none of the groups accounts for: work of the system itself, or of processes that
  /// came and went between two looks.
  ///
  /// Nothing when the groups add up to more. A parent gets the CPU time of a child only when the
  /// child has finished, so for one look their sum can be a little too high.
  public func untraced(_ resource: Resource, besides groups: [LoadGroup]) -> Double {
    max(0, amount(of: resource) - groups.reduce(0) { $0 + $1.amount(of: resource) })
  }
}
