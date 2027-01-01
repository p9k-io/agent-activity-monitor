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
  /// The pages that compressed memory takes up.
  public var compressed: UInt64
  /// The pages it was before it was compressed.
  public var packed: UInt64
  /// The pages that were compressed and moved to the disk, as many as they were before.
  public var swapped: UInt64
  /// The anonymous pages that programs have freed and the system has not taken back yet. Nil
  /// when the system does not tell.
  public var freed: UInt64?

  public init(
    anonymous: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, packed: UInt64,
    swapped: UInt64, freed: UInt64?
  ) {
    self.anonymous = anonymous
    self.purgeable = purgeable
    self.wired = wired
    self.compressed = compressed
    self.packed = packed
    self.swapped = swapped
    self.freed = freed
  }
}

/// What takes up the memory of the whole Mac, in bytes.
public struct MachineMemory: Sendable, Equatable {
  public let physical: UInt64
  /// What programs and the system hold and cannot do without. The system counts what programs
  /// have freed as used too. That is left out here as far as it is known.
  public let used: UInt64
  /// What programs and the system hold, with what was compressed or moved to the disk counted as
  /// large as it was. The memory of a process is counted like that, so the processes add up to
  /// this and not to what is used. A Mac that has run short of memory can hold more than it has.
  public let held: UInt64
  /// How much of the disk is taken up by memory that was moved there.
  public let swapUsed: UInt64
  /// What programs have freed and the system has not taken back yet. It slows nothing down,
  /// because whoever needs memory gets it at once. Nil when the system does not tell.
  public let freed: UInt64?
  public let pressure: MemoryPressure

  /// - Parameter held: Without it, nothing is compressed or on the disk.
  public init(
    physical: UInt64, used: UInt64, held: UInt64? = nil, swapUsed: UInt64, freed: UInt64?,
    pressure: MemoryPressure
  ) {
    self.physical = physical
    self.used = used
    self.held = held ?? used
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
    let uncompressed = pages.anonymous - dispensable + pages.wired
    self.init(
      physical: physical,
      used: (uncompressed + pages.compressed) * pageSize,
      held: (uncompressed + max(pages.compressed, pages.packed) + pages.swapped) * pageSize,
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
  /// How long the Mac was awake between the readings.
  public let awake: Duration
  public let cores: Int
  /// CPU use of all cores together, from 0 to 100.
  public let cpuPercent: Double
  public let memory: MachineMemory
  /// Bytes read from the disk.
  public let readPerSecond: Double
  /// Bytes written to the disk.
  public let writtenPerSecond: Double

  public init(
    takenAt: Date, startedAt: Date, awake: Duration, cores: Int, cpuPercent: Double,
    memory: MachineMemory, readPerSecond: Double, writtenPerSecond: Double
  ) {
    self.takenAt = takenAt
    self.startedAt = startedAt
    self.awake = awake
    self.cores = cores
    self.cpuPercent = cpuPercent
    self.memory = memory
    self.readPerSecond = readPerSecond
    self.writtenPerSecond = writtenPerSecond
  }

  /// Nil when the Mac was not awake between the readings or its ticks did not move, because
  /// then there is nothing to tell its load by.
  public init?(previous: MachineCounters, current: MachineCounters) {
    let awake = current.awake - previous.awake
    // The system may answer with ticks up to a second old when programs ask it often. Their
    // ratio holds all the same, which a division by the time between the readings would not.
    let busy = Self.ticks(from: previous.busyTicks, to: current.busyTicks)
    let total = Self.ticks(from: previous.totalTicks, to: current.totalTicks)
    guard awake > .zero, total > 0 else { return nil }
    let moved = current.disk.added(since: previous.disk)
    self.init(
      takenAt: current.takenAt, startedAt: current.startedAt, awake: awake, cores: current.cores,
      cpuPercent: min(100, busy / total * 100), memory: current.memory,
      readPerSecond: Double(moved.read) / awake.seconds,
      writtenPerSecond: Double(moved.written) / awake.seconds)
  }

  /// The ticks between two sums of them. Only the last 32 bits of the difference mean anything,
  /// because that is all the kernel counts in. Read as a signed number they are right across a
  /// start over, and a sum that came out a few ticks short stays a small step back.
  private static func ticks(from earlier: UInt64, to later: UInt64) -> Double {
    Double(max(0, Int32(truncatingIfNeeded: later &- earlier)))
  }
}
