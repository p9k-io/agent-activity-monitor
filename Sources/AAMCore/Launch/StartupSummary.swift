import Foundation

public struct StartupSummary: Sendable, Equatable {
  public enum Destination: Sendable { case startup }
  public let destination = Destination.startup
  public let beforeLogin: String
  public let recordedRanges: String
  public let missingRanges: String
  public let changes: StartupChanges?
  public let nextStep: StartupLoad.NextStep?
  public let firstLookNote: String
  public let load: StartupLoad.Summary?

  public init?(timeline: StartupTimeline, load: StartupLoad, changes: StartupChanges?) {
    guard timeline.consoleLogin?.time == load.login else { return nil }
    beforeLogin = timeline.beforeLogin
    recordedRanges = load.recordedRanges
    missingRanges = load.missingRanges
    firstLookNote = load.firstLookNote
    self.changes = changes
    self.load = load.summary
    nextStep = load.nextSteps.first
  }

  /// Leave five minutes for a delayed look or a restart. Never catch up hours later.
  public static func isTimely(login: Date, now: Date) -> Bool {
    let elapsed = now.timeIntervalSince(login)
    return elapsed >= StartupLoad.duration && elapsed < StartupLoad.duration + 300
  }
}
