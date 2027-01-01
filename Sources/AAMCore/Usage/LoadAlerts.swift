import Foundation

/// Decides when load is worth telling a person about: a Culprit that does not stop, and an
/// overload of the whole Mac.
///
/// A stretch of load is told about once. When a Culprit stops being one and becomes one again
/// later, that is a new stretch. Of an overload that holds even when the app is started again
/// meanwhile.
public struct LoadAlerts: Sendable {
  /// How long nothing is said about another overload. Tests alone can cause three in an hour, and
  /// whoever is told about each of them soon switches the alerts off.
  private static let pause: TimeInterval = 30 * 60

  /// How long a Culprit must have been one without a break.
  public var after: Duration
  /// CPU use, in percent of one core, below which a Culprit is not worth an alert.
  public var above: Double

  private var told: Set<String> = []
  /// What the next run of the app has to know. It changes only when something was decided.
  public private(set) var overloads = OverloadMemory()
  /// The known overload that lasted when the run before was over, until it is clear whether it
  /// goes on.
  private var interrupted: InterruptedOverload?

  public init(after: Duration, above: Double = 0) {
    self.after = after
    self.above = above
  }

  /// The Culprits to tell about now. Each is returned once per stretch of load.
  public mutating func due(_ culprits: [TrackedCulprit], now: Date) -> [TrackedCulprit] {
    // A Culprit that is gone starts over when it comes back.
    told.formIntersection(culprits.map(\.id))
    return culprits.filter { tracked in
      tracked.culprit.cpuPercent >= above
        && now.timeIntervalSince(tracked.hotSince) >= after.seconds
        && told.insert(tracked.id).inserted
    }
  }

  /// What an alert says.
  public static func text(
    for tracked: TrackedCulprit, now: Date, locale: Locale = .current
  ) -> String {
    "\(tracked.culprit.title) has been using "
      + "\(Format.cpu(tracked.culprit.cpuPercent, locale: locale)) CPU "
      + "for \(Format.span(from: tracked.hotSince, to: now))."
  }

  // MARK: Overload

  /// Goes on where the run of the app before was over. Call it before the first look.
  ///
  /// - Parameter lastSeen: The overload that one has seen last, whether it is known or not.
  public mutating func goOn(with overloads: OverloadMemory, lastSeen: SeenOverload?) {
    self.overloads = overloads
    interrupted = lastSeen.flatMap {
      $0.beganAt == overloads.known ? InterruptedOverload(seenAt: $0.seenAt) : nil
    }
  }

  /// The overload that lasts now when it is time to tell about it. Each is returned once, and
  /// not within half an hour of the one before. One that is still there after that is returned
  /// then. Ask at every look, also when there is none.
  ///
  /// - Parameter reading: The measurement used by the detector, absent when counters are missing.
  /// - Parameter isOn: Whether a person would be told. One that they were not told about is not
  ///   returned later, and keeps no other one quiet. Nil when nobody knows yet: then nothing is
  ///   decided.
  public mutating func due(
    _ overload: Overload?, now: Date, reading: MachineLoad?, isOn: Bool? = true
  ) -> Overload? {
    // A missing measurement can time out a restart, but proves neither load nor calm.
    guard reading != nil else {
      if interrupted != nil { recognize(nil, now: now, reading: nil) }
      return nil
    }
    recognize(overload, now: now, reading: reading)
    return decide(overload, now: now, isOn: isOn)
  }

  /// For callers that already know the outcome of a look. Here nil means an observed absence.
  public mutating func due(_ overload: Overload?, now: Date, isOn: Bool? = true) -> Overload? {
    recognize(overload, now: now, reading: nil)
    return decide(overload, now: now, isOn: isOn)
  }

  private mutating func decide(_ overload: Overload?, now: Date, isOn: Bool?) -> Overload? {
    guard let isOn, let overload, overload.beganAt != overloads.known else { return nil }
    guard isOn else {
      overloads.known = overload.beganAt
      return nil
    }
    // A clock that was set back puts the last time in the future.
    let isRecent = overloads.toldAt.map { (0..<Self.pause).contains(now.timeIntervalSince($0)) }
    if isRecent == true { return nil }
    overloads = OverloadMemory(toldAt: now, known: overload.beganAt)
    return overload
  }

  /// Finds out whether an overload is the one from before the app was started again. This run gives
  /// it another beginning, and by that it is known from then on.
  private mutating func recognize(_ overload: Overload?, now: Date, reading: MachineLoad?) {
    if interrupted?.look(at: now, reading: reading) == false { interrupted = nil }
    guard let overload else {
      // While a new run is still measuring its first minute, absence is not an observed end.
      // Once it is, keep the half hour but let the next run recognize a new overload.
      if interrupted == nil { overloads.known = nil }
      return
    }
    guard interrupted != nil else { return }
    overloads.known = overload.beganAt
    interrupted = nil
  }

  /// What an alert about an overload is headed.
  public static func title(for overload: Overload) -> String {
    switch overload.firstCause {
    case .cpu: "This Mac is overloaded"
    case .memory: "Memory is running out"
    }
  }

  /// What it says: the programs to look at first, with what they take.
  public static func text(for overload: Overload, locale: Locale = .current) -> String {
    let programs = overload.heaviest.enumerated().map { place, share in
      let name = share.program.name
      return switch overload.firstCause {
      case .cpu:
        name + (place == 0 ? " uses " : " ")
          + Format.wholeCPU(share.usage.cpuPercent, locale: locale) + (place == 0 ? " CPU" : "")
      case .memory:
        name + (place == 0 ? " holds " : " ") + Format.memory(share.memoryBytes)
      }
    }
    return (programs.isEmpty ? LoadList.noProgramStandsOut : programs.joined(separator: ", ")) + "."
  }
}

/// What a person has heard about overloads, as far as the next run of the app has to know it.
/// Otherwise every update of the app could bring another alert.
public struct OverloadMemory: Sendable, Equatable, Codable {
  /// When they were told about one the last time.
  public var toldAt: Date?
  /// The one nothing more is said about, by the moment it began.
  public var known: Date?

  public init(toldAt: Date? = nil, known: Date? = nil) {
    self.toldAt = toldAt
    self.known = known
  }
}

/// An overload, and the last look that has found it.
public struct SeenOverload: Sendable, Equatable, Codable {
  public let beganAt: Date
  public let seenAt: Date

  public init(beganAt: Date, seenAt: Date) {
    self.beganAt = beganAt
    self.seenAt = seenAt
  }
}

/// An overload that lasted when the app stopped looking. Whoever looks next takes a minute to find
/// it, and cannot know that it is older than their own first look.
private struct InterruptedOverload {
  private var last: Date
  private var started = false
  private var detector = OverloadDetector()

  init(seenAt: Date) { last = seenAt }

  /// The first look starts the clock. Missing counters cannot keep extending the gap.
  mutating func look(at now: Date, reading: MachineLoad?) -> Bool {
    let time = reading?.takenAt ?? now
    guard (0...OverloadDetector.longestGap.seconds).contains(time.timeIntervalSince(last))
    else { return false }
    if !started || reading != nil { last = time }
    started = true
    guard let reading else { return true }
    return detector.continuesOverload(with: reading)
  }
}
