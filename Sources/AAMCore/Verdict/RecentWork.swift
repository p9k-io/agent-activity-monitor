import Foundation

/// What some processes did lately, taken together. Whoever worked last decides.
struct RecentWork {
  /// How long after its last work a process still counts as working, in seconds.
  private static let justNow: TimeInterval = 120
  /// How long nobody may have worked before something can go, in seconds.
  static let longEnough: TimeInterval = 600

  private let now: Date
  /// Whether one of them is working.
  private(set) var isBusy = false
  /// Since when the one works that has worked without a break for longest, as far as anybody saw.
  private(set) var busySince: Date?
  /// When the last of those that work no more was seen working.
  private(set) var seenWorkingAt: Date?
  /// Since when all of those have been seen idle that nobody has seen stop working. What they did
  /// before cannot be told: nobody watched them, or they worked while nobody looked.
  private(set) var seenIdleSince: Date?
  /// Whether nobody watches one of them.
  private(set) var hasUnwatched = false

  init(_ idleTimes: some Sequence<IdleTime>, now: Date) {
    self.now = now
    for idle in idleTimes {
      switch idle {
      case .notWatched: hasUnwatched = true
      case .busy(let since):
        isBusy = true
        busySince = [busySince, since].compactMap(\.self).min()
      case .idle(let since, exactly: true): seenWorkingAt = max(seenWorkingAt ?? since, since)
      case .idle(let since, exactly: false): seenIdleSince = max(seenIdleSince ?? since, since)
      }
    }
  }

  /// Whether one of them works right now, or did a moment ago.
  var isWorking: Bool {
    isBusy || seenWorkingAt.map { now.timeIntervalSince($0) <= Self.justNow } ?? false
  }

  /// Whether nobody can tell that none of them works right now.
  var mayBeWorking: Bool {
    hasUnwatched || seenIdleSince.map { now.timeIntervalSince($0) <= Self.justNow } ?? false
  }

  /// Since when none of them has done anything, and whether that did not begin earlier. Nil while
  /// one of them works, and when nobody can tell.
  var rest: (since: Date, isExact: Bool)? {
    guard !isBusy, !hasUnwatched else { return nil }
    guard let seenIdleSince else { return seenWorkingAt.map { ($0, true) } }
    guard let seenWorkingAt, seenWorkingAt >= seenIdleSince else { return (seenIdleSince, false) }
    return (seenWorkingAt, true)
  }

  /// The same when it is long enough for something to go.
  var longRest: (since: Date, isExact: Bool)? {
    rest.flatMap { Self.isLongEnough(since: $0.since, now: now) ? $0 : nil }
  }

  /// Since when they have worked or done nothing, as a sentence without its full stop. Nil when
  /// nobody can tell.
  var text: String? {
    if let busySince {
      return "Working without a break for \(Format.span(from: busySince, to: now))"
    }
    if isBusy { return "Working right now" }
    return rest.map {
      "Idle for \($0.isExact ? "" : "at least ")\(Format.span(from: $0.since, to: now))"
    }
  }

  /// For how long they have been seen idle, when that is too short to tell anything: "only 3 min".
  var tooBriefly: String? {
    guard let seenIdleSince, !Self.isLongEnough(since: seenIdleSince, now: now) else { return nil }
    return now.timeIntervalSince(seenIdleSince) < 60
      ? "less than a minute" : "only \(Format.minutes(from: seenIdleSince, to: now))"
  }

  static func isLongEnough(since date: Date, now: Date) -> Bool {
    now.timeIntervalSince(date) >= longEnough
  }
}
