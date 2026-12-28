import AAMCore
import Foundation

/// How the Cleanup rules a person has switched on get to know the looks. The app carries out what
/// they decide: nothing here ends a process.
extension Sampler {
  /// Lets the rules decide about a look, and remembers whom they watch, so that the next one asks
  /// about them.
  ///
  /// - Parameter kept: What a person has chosen to keep. Nil when that could not be read.
  /// - Returns: What the looks after this one should know because of that. Something new may be
  ///   there at every look, so the rules hear from launchd no sooner than whoever shows it.
  func judgeCleanup(at sample: inout Sample, kept: [Kept]?) -> SampleDetail {
    let reading = sample.observation
    let rules = settings.cleanupRules
    let candidates = StalenessRules(
      ownUser: ownUser, thresholds: settings.thresholds, catalog: builder.catalog
    ).candidates(
      for: rules.enabled, in: reading, memory: sample.memory, launch: sample.facts.launch,
      now: sample.takenAt)
    // Most of the time there is nothing to watch, and nobody has to find out what can go.
    let canGo =
      candidates.findings.isEmpty ? [] : sample.canGo ?? builder.profiler(of: sample).canGo
    sample.cleanup = cleanup.judge(
      candidates.findings, offered: Set(canGo.flatMap(\.processes)),
      thresholds: settings.thresholds, rules: rules, reading: reading, memory: sample.memory,
      sockets: sample.facts.sockets, stillness: builder.stillnessSigns,
      kept: kept.map { Set($0.map(\.key)) },
      planner: CleanupPlanner(ownUser: ownUser, protectingAppIn: reading.tree),
      canNotify: settings.canNotify, now: sample.takenAt, catalog: builder.catalog)
    return candidates.needsYoungerLaunchState ? .launchItems : []
  }

  /// - Parameters:
  ///   - order: What the app has carried out of a look.
  ///   - left: What was asked to exit and did not. It is left to a person from now on.
  public func didCarryOut(
    _ order: AutomaticCleanup.Order, left: Set<ProcessRecord.Key>
  ) {
    cleanup.didCarryOut(order, left: left)
  }
}
