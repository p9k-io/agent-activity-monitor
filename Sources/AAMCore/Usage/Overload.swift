import Foundation

/// A time in which the Mac as a whole cannot keep up.
public struct Overload: Sendable, Equatable {
  public enum Cause: String, Sendable, CaseIterable {
    /// All cores together are almost full.
    case cpu
    /// The system struggles to find memory for whoever asks for it.
    case memory

    /// What there is too little of.
    var resource: Resource {
      switch self {
      case .cpu: .cpu
      case .memory: .memory
      }
    }
  }

  /// What makes it last right now.
  public private(set) var causes: Set<Cause>
  /// The one of them that has been there the longest.
  public private(set) var firstCause: Cause
  public let beganAt: Date
  /// Nil while it lasts.
  public var endedAt: Date?
  /// Up to three programs that take the most of what the first cause is about, the heaviest
  /// first. What they use is the average of the last minute, what they hold is as of now.
  public var heaviest: [ProgramShare]

  /// - Parameter causes: Everything that makes it last. The first cause may be left out.
  public init(
    firstCause: Cause, causes: Set<Cause> = [], beganAt: Date, endedAt: Date? = nil,
    heaviest: [ProgramShare]
  ) {
    self.firstCause = firstCause
    self.causes = causes.union([firstCause])
    self.beganAt = beganAt
    self.endedAt = endedAt
    self.heaviest = heaviest
  }

  /// - Parameters:
  ///   - new: What would be enough for an overload to begin.
  ///   - lasting: What is enough for one to go on. Not empty, or this one would be over.
  fileprivate mutating func goOn(with new: Set<Cause>, lasting: Set<Cause>) {
    causes = causes.union(new).intersection(lasting)
    // None of its causes is left, but something else keeps it from being over.
    if causes.isEmpty { causes = lasting }
    if !causes.contains(firstCause), let next = causes.first { firstCause = next }
  }
}

/// Tells when the Mac is overloaded, from what each look says about the whole of it.
///
/// Real overloads come in waves: tests fill the CPU for fifty seconds, it drops for a moment and
/// fills up again. So the average of the last minute decides, and not a minute without a break.
/// All times are times awake.
public struct OverloadDetector: Sendable {
  public enum Change: Sendable, Equatable {
    case began(Overload)
    case ended(Overload)
  }

  /// How long something has to go on before it counts.
  fileprivate static let minute: Duration = .seconds(60)
  /// After a longer gap between two looks nobody can tell what was in between.
  static let longestGap: Duration = .seconds(120)
  /// CPU use of all cores together, in percent, from which an overload begins.
  private static let busy = 90.0
  /// The same below which one ends. It lies lower, or an overload would come and go all the time.
  private static let calm = 75.0

  /// The overload that lasts now.
  public private(set) var current: Overload?

  /// The looks of the last minute, the oldest first.
  private var looks = Minute<MachineLoad>()
  private var shares = Minute<[ProgramShare]>()
  /// How long looks have followed each other without a gap.
  private var watched = Duration.zero
  private var memory: MemoryStretch?

  public init() {}

  /// Between measurements a look can show the last overload only until the gap is too long.
  package func current(at time: Date) -> Overload? {
    guard let last = looks.latest,
      time.timeIntervalSince(last.takenAt) <= Self.longestGap.seconds
    else { return nil }
    return current
  }

  /// While a new run is still finding its first overload, follow one already known to the
  /// previous run. A calm first measurement rules it out. After that the same minute of CPU
  /// and normal memory as in the running detector ends it, even if the cause has changed.
  mutating func continuesOverload(with load: MachineLoad) -> Bool {
    guard load.awake <= Self.longestGap else { return false }
    if looks.latest == nil && load.memory.pressure == .normal && load.cpuPercent < Self.calm {
      return false
    }
    remember(load)
    guard let memory else { return false }
    return memory.isShort || memory.lasted < Self.minute || averageCPU >= Self.calm
  }

  /// Takes in one look.
  ///
  /// - Parameters:
  ///   - load: What the whole Mac did since the look before.
  ///   - programs: What every program took in the same time.
  @discardableResult
  public mutating func update(_ load: MachineLoad, programs: [ProgramShare]) -> Change? {
    update(load, programs: programs, elapsed: load.awake)
  }

  /// Process snapshots can keep coming while the machine counters are missing. Each describes
  /// only the time awake since the previous snapshot, even when the counters cover a longer span.
  @discardableResult
  package mutating func update(
    _ load: MachineLoad?, programs: [ProgramShare], elapsed: Duration
  ) -> Change? {
    guard let load else {
      shares.append(programs, for: elapsed)
      return nil
    }
    let previous = looks.latest?.takenAt
    let isFollowing = follows(load, previous)
    if !isFollowing {
      looks = Minute()
      if previous != nil { shares = Minute() }
      memory = nil
    }
    shares.append(programs, for: elapsed)
    watched = isFollowing ? watched + load.awake : .zero
    remember(load)

    if !isFollowing, let previous, let interrupted = current {
      // It may have ended any time since then.
      return end(interrupted, at: previous)
    }
    return judge(load)
  }

  /// Whether nothing is unknown between a look and the one before it.
  private func follows(_ load: MachineLoad, _ previous: Date?) -> Bool {
    guard let previous else { return false }
    return load.awake <= Self.longestGap
      && load.takenAt.timeIntervalSince(previous) <= Self.longestGap.seconds
  }

  private mutating func remember(_ load: MachineLoad) {
    looks.append(load, for: load.awake)

    let isShort = load.memory.pressure != .normal
    if memory?.isShort == isShort {
      memory?.lasted += load.awake
    } else {
      memory = MemoryStretch(isShort: isShort, since: load.takenAt)
    }
  }

  private mutating func judge(_ load: MachineLoad) -> Change? {
    guard let memory else { return nil }
    let average = watched >= Self.minute ? averageCPU : nil
    let hasLasted = memory.lasted >= Self.minute

    // What is enough for an overload to begin, with the moment it began.
    var new: [Overload.Cause: Date] = [:]
    if let average, average >= Self.busy { new[.cpu] = minuteBeganAt }
    if load.memory.pressure == .critical || memory.isShort && hasLasted {
      new[.memory] = memory.since
    }
    guard var overload = current else { return begin(new) }

    // What is enough for one to go on.
    var lasting: Set<Overload.Cause> = []
    if let average, average >= Self.calm { lasting.insert(.cpu) }
    if memory.isShort || !hasLasted { lasting.insert(.memory) }
    guard !lasting.isEmpty else { return end(overload, at: load.takenAt) }

    overload.goOn(with: Set(new.keys), lasting: lasting)
    overload.heaviest = heaviest(by: overload.firstCause.resource)
    current = overload
    return nil
  }

  private mutating func begin(_ causes: [Overload.Cause: Date]) -> Change? {
    let first = causes.min { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) }
    guard let first else { return nil }
    let overload = Overload(
      firstCause: first.key, causes: Set(causes.keys), beganAt: first.value,
      heaviest: heaviest(by: first.key.resource))
    current = overload
    return .began(overload)
  }

  private mutating func end(_ overload: Overload, at time: Date) -> Change {
    var ended = overload
    ended.endedAt = time
    current = nil
    return .ended(ended)
  }

  // MARK: The last minute

  private var averageCPU: Double {
    let sum = looks.parts.reduce(0) { $0 + $1.value.cpuPercent * $1.weight.seconds }
    return sum / looks.duration.seconds
  }

  private var minuteBeganAt: Date? {
    looks.parts.first.map { $0.value.takenAt.addingTimeInterval(-$0.weight.seconds) }
  }

  /// What programs use is the average of the minute. When many processes end at once, one look
  /// finds the last of what they used at whoever ran them. But memory is held by those that have
  /// it now: a program that is gone holds none, and one can take a lot within seconds.
  private func heaviest(by resource: Resource) -> [ProgramShare] {
    var programs: [String: ProgramShare] = [:]
    for look in shares.parts {
      let weight = look.weight / shares.duration
      for share in look.value {
        programs[share.program.name, default: ProgramShare(program: share.program)]
          .usage.add(share.usage, weight: weight)
      }
    }
    for share in shares.latest ?? [] {
      programs[share.program.name, default: ProgramShare(program: share.program)].memoryBytes =
        share.memoryBytes
    }
    return programs.values.heaviest(3, by: resource)
  }
}

/// Only the part of each reading that lies in the last minute awake.
private struct Minute<Value: Sendable>: Sendable {
  private(set) var parts: [(value: Value, weight: Duration)] = []
  private(set) var duration = Duration.zero
  private(set) var latest: Value?

  mutating func append(_ value: Value, for elapsed: Duration) {
    latest = value
    guard elapsed > .zero else { return }
    parts.append((value, elapsed))
    duration += elapsed
    while duration > OverloadDetector.minute {
      let cut = min(duration - OverloadDetector.minute, parts[0].weight)
      parts[0].weight -= cut
      duration -= cut
      if parts[0].weight == .zero { parts.removeFirst() }
    }
  }
}

/// A time in which memory was short all along, or never.
private struct MemoryStretch: Sendable {
  let isShort: Bool
  /// The first look that found it so.
  let since: Date
  var lasted = Duration.zero
}
