import Foundation

/// Decides when load is worth telling a person about: a Culprit that does not stop, and an
/// overload of the whole Mac.
///
/// A stretch of load is told about once. When a Culprit stops being one and becomes one again
/// later, that is a new stretch.
public struct LoadAlerts: Sendable {
  /// How long nothing is said about another overload. Tests alone can cause three in an hour, and
  /// whoever is told about each of them soon switches the alerts off.
  private static let pause: TimeInterval = 30 * 60

  /// How long a Culprit must have been one without a break.
  public var after: Duration
  /// CPU use, in percent of one core, below which a Culprit is not worth an alert.
  public var above: Double

  private var told: Set<String> = []
  /// The overload nothing more is said about, by the moment it began.
  private var knownOverload: Date?
  /// When a person was told about one the last time.
  private var toldOfOverloadAt: Date?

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

  /// The overload that lasts now when it is time to tell about it. Each is returned once, and
  /// not within half an hour of the one before. One that is still there after that is returned
  /// then.
  ///
  /// - Parameter isOn: Whether a person would be told. One that they were not told about is not
  ///   returned later, and keeps no other one quiet.
  public mutating func due(_ overload: Overload?, now: Date, isOn: Bool = true) -> Overload? {
    guard let overload, overload.beganAt != knownOverload else { return nil }
    guard isOn else {
      knownOverload = overload.beganAt
      return nil
    }
    // A clock that was set back puts the last time in the future.
    let isRecent = toldOfOverloadAt.map { (0..<Self.pause).contains(now.timeIntervalSince($0)) }
    if isRecent == true { return nil }
    knownOverload = overload.beganAt
    toldOfOverloadAt = now
    return overload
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
    return programs.isEmpty ? "No program stands out." : programs.joined(separator: ", ") + "."
  }
}
