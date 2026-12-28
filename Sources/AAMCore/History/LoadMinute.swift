import Foundation

/// What one program used over some time, by the name that may be stored.
public struct ProgramTotal: Sendable, Equatable, Identifiable {
  /// Stands for all programs that were too small for a line of their own.
  public static let others = "(other programs)"
  /// Stands for what the Mac used and nobody can tell for whom: work of the system itself, and of
  /// processes that came and went between two looks.
  public static let untraced = "(not traced)"

  public let program: String
  public var cpuSeconds: Double
  /// The most memory its processes held together at one look.
  public var peakMemoryBytes: UInt64
  public var bytesRead: UInt64
  public var bytesWritten: UInt64

  public init(
    program: String, cpuSeconds: Double, peakMemoryBytes: UInt64, bytesRead: UInt64,
    bytesWritten: UInt64
  ) {
    self.program = program
    self.cpuSeconds = cpuSeconds
    self.peakMemoryBytes = peakMemoryBytes
    self.bytesRead = bytesRead
    self.bytesWritten = bytesWritten
  }

  public var id: String { program }
}

/// What the whole Mac did in one minute.
public struct MachineMinute: Sendable, Equatable {
  /// Where the minute starts.
  public let start: Date
  /// CPU use of all cores together, from 0 to 100, on average.
  public var cpuPercent: Double
  /// The same at the look that found the most.
  public var peakCPUPercent: Double
  /// The memory in use at the last look, like the two below.
  public var memoryUsed: UInt64
  public var swapUsed: UInt64
  public var pressure: MemoryPressure
  public var bytesRead: UInt64
  public var bytesWritten: UInt64
  /// What caused an overload in that minute. Empty without one.
  public var overload: Set<Overload.Cause>

  public init(
    start: Date, cpuPercent: Double, peakCPUPercent: Double, memoryUsed: UInt64, swapUsed: UInt64,
    pressure: MemoryPressure, bytesRead: UInt64, bytesWritten: UInt64,
    overload: Set<Overload.Cause> = []
  ) {
    self.start = start
    self.cpuPercent = cpuPercent
    self.peakCPUPercent = peakCPUPercent
    self.memoryUsed = memoryUsed
    self.swapUsed = swapUsed
    self.pressure = pressure
    self.bytesRead = bytesRead
    self.bytesWritten = bytesWritten
    self.overload = overload
  }
}

/// One minute of the history of the load. What its programs used adds up to what the Mac used.
public struct LoadMinute: Sendable, Equatable {
  public let machine: MachineMinute
  /// By name, with one entry for what was too small for a line of its own and one for what could
  /// not be traced.
  public let programs: [ProgramTotal]
  /// When an overload began that was found in this minute. It takes about a minute to find one,
  /// so the minutes since then do not know of it. Nil when none was found.
  public let overloadedSince: Date?
  /// When the Mac started, as the clock told it then.
  public let macStartedAt: Date

  public init(
    machine: MachineMinute, programs: [ProgramTotal], overloadedSince: Date? = nil,
    macStartedAt: Date
  ) {
    self.machine = machine
    self.programs = programs
    self.overloadedSince = overloadedSince
    self.macStartedAt = macStartedAt
  }

  public var start: Date { machine.start }
  /// The CPU time the whole Mac used in it, as far as somebody looked.
  public var cpuSeconds: Double { programs.reduce(0) { $0 + $1.cpuSeconds } }
}
