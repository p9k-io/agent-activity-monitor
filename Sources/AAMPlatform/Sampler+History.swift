import AAMCore
import Foundation

/// How the looks get into the history that is kept in the store.
extension Sampler {
  /// How long it is known by the minute what programs used. Then the minutes are joined into hours.
  static let minuteRetention: TimeInterval = 3 * 24 * 3600

  /// Adds a look to the history of programs and of the whole Mac, and writes what is due.
  ///
  /// As a rule that is a minute as soon as it is over, together with what Sessions used. While the
  /// Mac is overloaded or short of memory it is every look, with all of the minute it lies in:
  /// that is when a Mac freezes, and then somebody will want to know what went on just before.
  func keepHistory(of sample: Sample, programs: [ProgramShare]) {
    let snapshot = sample.observation.snapshot
    programHistory.record(
      sample.machine, programs: programs, overload: sample.overload, at: snapshot.takenAt,
      awake: snapshot.awake)

    let isUrgent =
      sample.overload != nil || (sample.machine?.memory.pressure ?? .normal) != .normal
    let isDue = historyIsDue.now(
      at: snapshot.awake, every: programHistory.hasFinishedMinute ? .zero : nil)
    if isDue || isUrgent {
      saveHistory(ofSessions: isDue, includingRunningMinute: isUrgent)
    }
  }

  func saveHistory(ofSessions: Bool, includingRunningMinute: Bool) {
    // Taken out first: without a store it would otherwise pile up for as long as the app runs.
    let buckets = ofSessions ? history.drain() : []
    let minutes = programHistory.drain(includingRunning: includingRunningMinute)
    try? store?.record(buckets, load: minutes)
  }

  /// How many minutes of history wait to be written.
  public var historyBacklog: Int { history.count + programHistory.count }
}
