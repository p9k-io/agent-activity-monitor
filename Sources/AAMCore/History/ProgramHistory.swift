import Foundation

/// Adds up what the looks measured, minute by minute: what the whole Mac did, and for whom.
///
/// A minute is one by the clock, but what was used in it goes by the time the Mac was awake. So a
/// look is about the last seconds before it, however long the Mac slept in between, and a night
/// leaves no minutes behind.
public struct ProgramHistory: Sendable {
  /// So many seconds of a look on the other side of a full minute are only there because the clock
  /// is not that exact. They are no minute of their own.
  private static let sliver = 0.001

  private var minutes: [Date: [Look]] = [:]
  /// Minutes that were taken out before and could not be written.
  private var unwritten: [LoadMinute] = []
  private var last: (now: Date, awake: Duration)?
  /// When the overload began that lasted at the last look.
  private var knownOverload: Date?

  public init() {}

  /// How many minutes wait to be taken out, with the one that is not over yet.
  public var count: Int { minutes.count + unwritten.count }

  /// Whether one of them is over.
  public var hasFinishedMinute: Bool {
    !unwritten.isEmpty || minutes.keys.contains { $0 != running }
  }

  /// The minute the last look was in. Any other is over, even one that lies ahead: it is from
  /// before somebody set the clock back.
  private var running: Date? { last?.now.roundedDown(to: 60) }

  /// Takes in one look.
  ///
  /// - Parameters:
  ///   - load: What the whole Mac did since the look before. Without it nothing is recorded:
  ///     nobody could tell how much of it the programs were.
  ///   - programs: What every program took in the same time.
  ///   - overload: The one that lasts.
  ///   - awake: How long the Mac has been awake since it started, as in a `Snapshot`.
  public mutating func record(
    _ load: MachineLoad?, programs: [ProgramShare], overload: Overload?, at now: Date,
    awake: Duration
  ) {
    defer { last = (now, awake) }
    guard let last, let load else { return }
    let found = overload?.beganAt == knownOverload ? nil : overload?.beganAt
    knownOverload = overload?.beganAt
    for (minute, seconds) in Self.minutes(in: (awake - last.awake).seconds, before: now) {
      minutes[minute, default: []].append(
        Look(
          seconds: seconds, load: load, programs: programs, overload: overload?.causes ?? [],
          foundOverloadSince: found))
    }
  }

  /// Takes out the minutes that are over, the earliest first.
  ///
  /// - Parameter includingRunning: Whether the one that is not over comes too. It stays here, so
  ///   it comes again, and always as a whole.
  public mutating func drain(includingRunning: Bool = false) -> [LoadMinute] {
    let running = running
    var drained = unwritten
    unwritten = []
    for (start, looks) in minutes {
      if start != running {
        minutes[start] = nil
      } else if !includingRunning {
        continue
      }
      drained.append(LoadMinute(start: start, looks: looks))
    }
    return drained.sorted { $0.start < $1.start }
  }

  /// Takes back minutes that are over and could not be written, so that they come out again. They
  /// stay as they came out, because the looks they were made of would take far more memory.
  public mutating func putBack(_ taken: [LoadMinute]) {
    unwritten += taken
  }

  /// Divides the seconds before a moment among the minutes they lie in, each with its start.
  private static func minutes(
    in seconds: Double, before now: Date
  ) -> [(start: Date, seconds: Double)] {
    var parts: [(Date, Double)] = []
    var (rest, end) = (seconds, now.timeIntervalSinceReferenceDate)
    while rest > 0 {
      // What ends with a minute belongs to it, and not to the next one.
      let start = (end / 60).rounded(.up) * 60 - 60
      let part = min(rest, end - start)
      if part > sliver {
        parts.append((Date(timeIntervalSinceReferenceDate: start), part))
      }
      rest -= part
      end = start
    }
    return parts
  }
}

/// What a look found, as far as it is about one minute.
private struct Look: Sendable {
  let seconds: Double
  let load: MachineLoad
  let programs: [ProgramShare]
  let overload: Set<Overload.Cause>
  /// When the overload began, at the look that found it.
  let foundOverloadSince: Date?
}

// MARK: Adding up a minute

extension LoadMinute {
  /// - Parameter looks: At least one.
  fileprivate init(start: Date, looks: [Look]) {
    let seconds = looks.reduce(0) { $0 + $1.seconds }
    let last = looks[looks.count - 1].load
    var mac = Amount()
    for look in looks { mac.add(look.load, for: look.seconds) }
    self.init(
      machine: MachineMinute(
        start: start,
        cpuPercent: looks.reduce(0) { $0 + $1.load.cpuPercent * $1.seconds } / seconds,
        peakCPUPercent: looks.map(\.load.cpuPercent).max() ?? 0, memoryUsed: last.memory.used,
        swapUsed: last.memory.swapUsed, pressure: last.memory.pressure,
        bytesRead: mac.read.asBytes, bytesWritten: mac.written.asBytes,
        overload: looks.reduce(into: []) { $0.formUnion($1.overload) }),
      programs: Self.programs(in: looks, seconds: seconds, mac: mac),
      overloadedSince: looks.compactMap(\.foundOverloadSince).min(), macStartedAt: last.startedAt)
  }

  /// Who used, held, read and wrote how much of what the Mac did.
  private static func programs(
    in looks: [Look], seconds: Double, mac: Amount
  ) -> [ProgramTotal] {
    var amounts: [String: Amount] = [:]
    for (number, look) in looks.enumerated() {
      for share in look.programs {
        amounts[share.program.recordedName, default: Amount()]
          .add(share, for: look.seconds, look: number)
      }
    }
    let ranked = amounts.compactMap { name, amount in
      amount.weight(in: mac, seconds: seconds).map { (name: name, weight: $0) }
    }
    .filter { $0.name != ProgramTotal.others && $0.name != ProgramTotal.untraced }
    .sorted { ($1.weight, $0.name) < ($0.weight, $1.name) }
    let names = ranked.prefix(Amount.mostPrograms).map(\.name).sorted()

    // Whoever has no line of their own is one of the others. How much memory those held together
    // only a single look can tell.
    var others = Amount()
    var untracedMemory: UInt64 = 0
    let named = Set(names)
    for (name, amount) in amounts where !named.contains(name) {
      others.cpu += amount.cpu
      others.read += amount.read
      others.written += amount.written
    }
    for look in looks {
      var (small, all): (UInt64, UInt64) = (0, 0)
      for share in look.programs {
        all += share.memoryBytes
        if !named.contains(share.program.recordedName) { small += share.memoryBytes }
      }
      others.memory = max(others.memory, small)
      let held = look.load.memory.held
      untracedMemory = max(untracedMemory, held - min(held, all))
    }

    let lines = names.compactMap { amounts[$0] } + [others]
    let cpu = mac.cpu.divided(among: lines.map(\.cpu))
    let read = mac.read.asBytes.divided(among: lines.map(\.read))
    let written = mac.written.asBytes.divided(among: lines.map(\.written))
    let memory = lines.map(\.memory) + [untracedMemory]
    return zip(names + [ProgramTotal.others, ProgramTotal.untraced], memory).enumerated()
      .map { index, line in
        ProgramTotal(
          program: line.0, cpuSeconds: cpu[index], peakMemoryBytes: line.1, bytesRead: read[index],
          bytesWritten: written[index])
      }
      .filter { !$0.isEmpty }
      .sorted { $0.program < $1.program }
  }
}

extension ProgramTotal {
  /// Whether there is nothing to tell. A millionth of a second is what is left when numbers with
  /// fractions are added up and taken away again.
  fileprivate var isEmpty: Bool {
    cpuSeconds < 0.000_001 && peakMemoryBytes == 0 && bytesRead == 0 && bytesWritten == 0
  }
}

/// What a program, or the whole Mac, took in one minute.
private struct Amount {
  /// How many programs get a line of their own in a minute.
  static let mostPrograms = 40
  /// What it takes to get one: CPU use in percent of one core, bytes held, and bytes a second read
  /// and written together.
  private static let (enoughCPU, enoughMemory, enoughDisk) = (1.0, 200.0 * 1_048_576, 1_000_000.0)

  /// In seconds.
  var cpu = 0.0
  /// The most that was held at one look.
  var memory: UInt64 = 0
  var read = 0.0
  var written = 0.0
  /// What is held at the look that was added last, and which one it was.
  private var held: UInt64 = 0
  private var look: Int?

  /// Several programs may go by the name that is recorded. What they hold at the same look counts
  /// together.
  mutating func add(_ share: ProgramShare, for seconds: Double, look: Int) {
    cpu += share.usage.cpuPercent * seconds / 100
    read += share.usage.readPerSecond * seconds
    written += share.usage.writtenPerSecond * seconds
    held = share.memoryBytes + (self.look == look ? held : 0)
    self.look = look
    memory = max(memory, held)
  }

  mutating func add(_ load: MachineLoad, for seconds: Double) {
    cpu += load.cpuPercent * Double(load.cores) * seconds / 100
    read += load.readPerSecond * seconds
    written += load.writtenPerSecond * seconds
    memory = max(memory, load.memory.held)
  }

  /// The largest share it has in anything it took enough of. Nil when it took enough of nothing,
  /// and is too small for a line of its own.
  ///
  /// A share in what nobody took much of says nothing: when the disk is idle, whoever writes a few
  /// bytes to it writes most of them.
  func weight(in mac: Amount, seconds: Double) -> Double? {
    [
      (cpu, Self.enoughCPU * seconds / 100, mac.cpu),
      (Double(memory), Self.enoughMemory, Double(mac.memory)),
      (read + written, Self.enoughDisk * seconds, mac.read + mac.written),
    ]
    .filter { amount, enough, _ in amount >= enough }
    .map { amount, _, whole in amount / whole }
    .max()
  }
}

extension Double {
  /// As much of it as each part asks for, and at the end what nobody asked for.
  ///
  /// The parts can ask for more than there was. The system hands a parent the CPU time of a child
  /// only when the child has finished, and then all of it at once. In that case everybody gets less
  /// by the same share, and nothing is left.
  fileprivate func divided(among parts: [Double]) -> [Double] {
    let sum = parts.reduce(0, +)
    guard sum > self else { return parts + [self - sum] }
    return parts.map { $0 * (self / sum) } + [0]
  }

  /// In whole bytes. A drive that counts wrong can say more than any number of bytes can be, and
  /// that must not end the app.
  fileprivate var asBytes: UInt64 { UInt64(Swift.min(self, 0x1p62).rounded()) }
}

extension UInt64 {
  /// The same in whole bytes, of which none gets lost or comes twice when parts are rounded.
  fileprivate func divided(among parts: [Double]) -> [UInt64] {
    var (sum, given) = (0.0, 0 as UInt64)
    let shares = Double(self).divided(among: parts).dropLast().map { part in
      sum += part
      let upToHere = Swift.min(self, sum.asBytes)
      defer { given = upToHere }
      return upToHere - given
    }
    return shares + [self - given]
  }
}
