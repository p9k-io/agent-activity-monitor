import Foundation

/// The time somebody has been looking, without the time the Mac slept.
struct LookClock: Sendable {
  /// One look stands for no more time than this. What happened in the rest of it nobody has seen.
  private static let longestStep = Duration.seconds(60)
  /// How much more time than the Mac was awake may pass between two looks, in seconds. Above that
  /// the Mac has slept.
  private static let tolerance: TimeInterval = 5

  private var last: (date: Date, awake: Duration)?
  /// How long somebody has looked by now.
  private(set) var watched = Duration.zero
  /// How much of that came with this look.
  private(set) var step = Duration.zero
  /// How long somebody has looked since the Mac slept, or since nobody did for a while. Before
  /// either has happened, since the first look.
  private(set) var sinceGap = Duration.zero
  /// Whether it was sleep that came before.
  private(set) var isAfterSleep = false

  mutating func look(at snapshot: Snapshot) {
    defer { last = (snapshot.takenAt, snapshot.awake) }
    guard let last else { return }
    let awake = max(.zero, snapshot.awake - last.awake)
    step = min(awake, Self.longestStep)
    watched += step
    let slept = snapshot.takenAt.timeIntervalSince(last.date) - awake.seconds > Self.tolerance
    if slept || awake > Self.longestStep {
      sinceGap = .zero
      isAfterSleep = slept
    } else {
      sinceGap += step
    }
  }
}
