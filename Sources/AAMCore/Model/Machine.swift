import Foundation

/// How hard the system has to work to find memory for whoever asks for it.
public enum MemoryPressure: Int, Sendable {
  case normal = 1
  case warning = 2
  case critical = 4

  /// - Parameter level: As the kernel tells it. One that nobody here has heard of counts as the
  ///   nearest known one below it.
  public init(level: Int) {
    self = [.critical, .warning].first { $0.rawValue <= level } ?? .normal
  }
}

/// Pages of memory as the kernel counts them.
public struct MemoryPages: Sendable, Equatable {
  /// Memory of programs that no file stands behind.
  public var anonymous: UInt64
  /// The anonymous pages that programs let the system throw away when it runs short.
  public var purgeable: UInt64
  /// Pages that have to stay where they are, most of them the system's own.
  public var wired: UInt64
  /// The pages that compressed memory takes up, not the ones it was before.
  public var compressed: UInt64
  /// The anonymous pages that programs have freed and the system has not taken back yet. Nil
  /// when the system does not tell.
  public var freed: UInt64?

  public init(
    anonymous: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, freed: UInt64?
  ) {
    self.anonymous = anonymous
    self.purgeable = purgeable
    self.wired = wired
    self.compressed = compressed
    self.freed = freed
  }
}

/// What takes up the memory of the whole Mac, in bytes.
public struct MachineMemory: Sendable, Equatable {
  public let physical: UInt64
  /// What programs and the system hold and cannot do without. The system counts what programs
  /// have freed as used too. That is left out here as far as it is known.
  public let used: UInt64
  /// Memory that was moved to the disk.
  public let swapUsed: UInt64
  /// What programs have freed and the system has not taken back yet. It slows nothing down,
  /// because whoever needs memory gets it at once. Nil when the system does not tell.
  public let freed: UInt64?
  public let pressure: MemoryPressure

  public init(
    physical: UInt64, used: UInt64, swapUsed: UInt64, freed: UInt64?, pressure: MemoryPressure
  ) {
    self.physical = physical
    self.used = used
    self.swapUsed = swapUsed
    self.freed = freed
    self.pressure = pressure
  }

  /// Works out what is used from the pages the kernel counts.
  public init(
    physical: UInt64, pages: MemoryPages, pageSize: UInt64, swapUsed: UInt64,
    pressure: MemoryPressure
  ) {
    // The counts are read one after another, so for a moment they may not fit together.
    let dispensable = min(pages.anonymous, pages.purgeable + (pages.freed ?? 0))
    self.init(
      physical: physical,
      used: (pages.anonymous - dispensable + pages.wired + pages.compressed) * pageSize,
      swapUsed: swapUsed, freed: pages.freed.map { $0 * pageSize }, pressure: pressure)
  }
}

/// What the whole Mac has counted since it started, read at one moment. What it did takes two
/// readings to tell, see `MachineLoad`.
public struct MachineCounters: Sendable, Equatable {
  public let takenAt: Date
  /// When the Mac started.
  public let startedAt: Date
  /// How long the Mac had been awake by then, as in a `Snapshot`.
  public let awake: Duration
  public let cores: Int
  /// The ticks that all cores together spent working. The kernel counts each kind of tick in 32
  /// bits, so the counts start over, about once a month on a Mac with many cores.
  public let busyTicks: UInt64
  /// All ticks of all cores, with the ones they spent idle.
  public let totalTicks: UInt64
  /// The sum over the drives there are now. It drops when a drive goes away.
  public let disk: DiskBytes
  public let memory: MachineMemory

  public init(
    takenAt: Date, startedAt: Date, awake: Duration, cores: Int, busyTicks: UInt64,
    totalTicks: UInt64, disk: DiskBytes, memory: MachineMemory
  ) {
    self.takenAt = takenAt
    self.startedAt = startedAt
    self.awake = awake
    self.cores = cores
    self.busyTicks = busyTicks
    self.totalTicks = totalTicks
    self.disk = disk
    self.memory = memory
  }
}

/// What the whole Mac did between two readings of its counters, and its memory at the later one.
public struct MachineLoad: Sendable, Equatable {
  public let takenAt: Date
  /// When the Mac started.
  public let startedAt: Date
  public let cores: Int
  /// CPU use of all cores together, from 0 to 100.
  public let cpuPercent: Double
  public let memory: MachineMemory
  /// Bytes read from the disk.
  public let readPerSecond: Double
  /// Bytes written to the disk.
  public let writtenPerSecond: Double

  public init(
    takenAt: Date, startedAt: Date, cores: Int, cpuPercent: Double, memory: MachineMemory,
    readPerSecond: Double, writtenPerSecond: Double
  ) {
    self.takenAt = takenAt
    self.startedAt = startedAt
    self.cores = cores
    self.cpuPercent = cpuPercent
    self.memory = memory
    self.readPerSecond = readPerSecond
    self.writtenPerSecond = writtenPerSecond
  }

  /// Nil when the Mac was not awake between the readings or its ticks did not move, because
  /// then there is nothing to tell its load by.
  public init?(previous: MachineCounters, current: MachineCounters) {
    let span = (current.awake - previous.awake).seconds
    // The system may answer with ticks up to a second old when programs ask it often. Their
    // ratio holds all the same, which a division by the time between the readings would not.
    let busy = Self.ticks(from: previous.busyTicks, to: current.busyTicks)
    let total = Self.ticks(from: previous.totalTicks, to: current.totalTicks)
    guard span > 0, total > 0 else { return nil }
    let moved = current.disk.added(since: previous.disk)
    self.init(
      takenAt: current.takenAt, startedAt: current.startedAt, cores: current.cores,
      cpuPercent: min(100, busy / total * 100), memory: current.memory,
      readPerSecond: Double(moved.read) / span, writtenPerSecond: Double(moved.written) / span)
  }

  /// The ticks between two sums of them. Only the last 32 bits of the difference mean anything,
  /// because that is all the kernel counts in. Read as a signed number they are right across a
  /// start over, and a sum that came out a few ticks short stays a small step back.
  private static func ticks(from earlier: UInt64, to later: UInt64) -> Double {
    Double(max(0, Int32(truncatingIfNeeded: later &- earlier)))
  }
}
