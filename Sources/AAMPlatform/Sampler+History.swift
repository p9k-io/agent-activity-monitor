import AAMCore
import Foundation

/// How the looks get into the history that is kept in the store.
extension Sampler {
  /// How long it is known by the minute what programs used. Then the minutes are joined into hours.
  static let minuteRetention: TimeInterval = 3 * 24 * 3600
  /// How much is kept of what the store does not take.
  private static let unwrittenRetention: TimeInterval = 3600
  /// After so many refusals in a row the store is asked once a minute. It can take two seconds to
  /// say no, and it is given everything that waits each time.
  private static let mostRefusals = 6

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
    let isWaiting = programHistory.hasFinishedMinute && historyRefusals < Self.mostRefusals
    let isDue = historyIsDue.now(at: snapshot.awake, every: isWaiting ? .zero : nil)
    if isDue || isUrgent {
      saveHistory(
        ofSessions: isDue, includingRunningMinute: isUrgent,
        overload: sample.overload.map { SeenOverload(beganAt: $0.beganAt, seenAt: sample.takenAt) })
    }
  }

  /// Writes the minutes that are over. What cannot be written is due again at the next look.
  ///
  /// - Parameter overload: The one that lasts.
  func saveHistory(
    ofSessions: Bool, includingRunningMinute: Bool, overload: SeenOverload? = nil
  ) {
    // Taken out first: without a store it would otherwise pile up for as long as the app runs.
    let buckets = ofSessions ? history.drain() : []
    let minutes = programHistory.drain()
    // This one stays where it is and comes again, so it need not be put back.
    let running = includingRunningMinute ? programHistory.drain(includingRunning: true) : []
    guard let store else { return }
    do {
      try store.record(buckets, load: minutes + running, overload: overload)
      historyRefusals = 0
    } catch {
      // Then nothing of it is there, and nothing counts twice when all of it is written again.
      historyRefusals += 1
      let limit = last?.takenAt.addingTimeInterval(-Self.unwrittenRetention) ?? .distantPast
      let isRecent = { (minute: Date) in minute.addingTimeInterval(60) > limit }
      history.putBack(buckets.filter { isRecent($0.minute) })
      programHistory.putBack(minutes.filter { isRecent($0.start) })
    }
  }

  /// How many minutes of history wait to be written.
  public var historyBacklog: Int { history.count + programHistory.count }
}
