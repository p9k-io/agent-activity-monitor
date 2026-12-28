import AAMCore
import Foundation

/// Somebody who looks at a made-up Mac again and again and keeps the history of its load. The epoch
/// is the start of a minute.
struct LoadWatcher {
  static let megabyte: UInt64 = 1 << 20
  static let macStartedAt = epoch.addingTimeInterval(-3600)

  var history = ProgramHistory()
  private(set) var now: Date
  private(set) var awake = Duration.seconds(3600)
  let cores: Int

  /// Takes the first look, which has nothing to compare with.
  init(after seconds: TimeInterval = 0, cores: Int = 4) {
    now = epoch.addingTimeInterval(seconds)
    self.cores = cores
    history.record(nil, programs: [], overload: nil, at: now, awake: awake)
  }

  /// - Parameters:
  ///   - seconds: How long after the look before, awake.
  ///   - asleep: How long the Mac slept in between.
  ///   - cpu: What all programs and the system used together, in percent of one core.
  ///   - read: Megabytes a second, a million bytes each. The same goes for `written`.
  mutating func look(
    after seconds: Double = 10, asleep: Double = 0, cpu: Double = 0, megabytes: UInt64 = 0,
    read: Double = 0, written: Double = 0, swap: UInt64 = 0, pressure: MemoryPressure = .normal,
    overload: Overload? = nil, startedAt: Date = Self.macStartedAt, _ programs: ProgramShare...
  ) {
    look(
      after: seconds, asleep: asleep, cpu: cpu, megabytes: megabytes, read: read,
      written: written, swap: swap, pressure: pressure, overload: overload, startedAt: startedAt,
      programs: programs)
  }

  mutating func look(
    after seconds: Double = 10, asleep: Double = 0, cpu: Double = 0, megabytes: UInt64 = 0,
    read: Double = 0, written: Double = 0, swap: UInt64 = 0, pressure: MemoryPressure = .normal,
    overload: Overload? = nil, startedAt: Date = Self.macStartedAt, programs: [ProgramShare]
  ) {
    now += seconds + asleep
    awake += .seconds(seconds)
    let load = MachineLoad(
      takenAt: now, startedAt: startedAt, awake: .seconds(seconds), cores: cores,
      cpuPercent: cpu / Double(cores),
      memory: MachineMemory(
        physical: 64_000 * Self.megabyte, used: megabytes * Self.megabyte,
        swapUsed: swap * Self.megabyte, freed: nil, pressure: pressure),
      readPerSecond: read * 1_000_000, writtenPerSecond: written * 1_000_000)
    history.record(load, programs: programs, overload: overload, at: now, awake: awake)
  }

  /// A look at which the Mac does not tell its load.
  mutating func lookInVain(after seconds: Double = 10, _ programs: ProgramShare...) {
    now += seconds
    awake += .seconds(seconds)
    history.record(nil, programs: programs, overload: nil, at: now, awake: awake)
  }
}

extension ProgramShare {
  /// What a program takes at one look: percent of one core, megabytes, and millions of bytes a
  /// second.
  ///
  /// - Parameter recorded: The name that may be stored, when it is another one.
  static func taking(
    _ name: String, recorded: String? = nil, cpu: Double = 0, megabytes: UInt64 = 0,
    read: Double = 0, written: Double = 0
  ) -> ProgramShare {
    ProgramShare(
      program: Program(name: name, recordedName: recorded ?? name),
      usage: ProcessUsage(
        ownPercent: cpu, readPerSecond: read * 1_000_000, writtenPerSecond: written * 1_000_000),
      memoryBytes: megabytes * LoadWatcher.megabyte)
  }
}

extension LoadMinute {
  /// What is recorded under one name.
  subscript(_ name: String) -> ProgramTotal? {
    programs.first { $0.program == name }
  }
}
