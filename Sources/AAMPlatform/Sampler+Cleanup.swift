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
    recallWhatIsLeft()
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
      kept: knowsWhatIsLeft ? kept.map { Set($0.map(\.key)) } : nil,
      planner: CleanupPlanner(ownUser: ownUser, protectingAppIn: reading.tree),
      canNotify: settings.canNotify, now: sample.takenAt, catalog: builder.catalog)
    return candidates.needsYoungerLaunchState ? .launchItems : []
  }

  /// What a person has chosen to keep, with whatever that has started since. Nil when it could not be
  /// read.
  func whatIsKept(at reading: Reading) -> [Kept]? {
    guard let kept = try? store?.kept(in: reading.snapshot) else { return nil }
    var followers = followers
    let joined = followers.join(
      kept, in: reading.tree, now: reading.snapshot.takenAt, catalog: builder.catalog)
    // What could not be written down joins once more at the next look.
    if joined.isEmpty || (try? store?.keep(joined)) != nil { self.followers = followers }
    return kept + joined
  }

  /// Reads once what did not exit before the app was started again. For as long as that cannot be
  /// read, the rules end nothing, as when nobody can tell what a person keeps: they would ask it a
  /// second time.
  private func recallWhatIsLeft() {
    guard !knowsWhatIsLeft, let left = try? store?.leftToPerson() else { return }
    cleanup.leaveToPerson(left)
    knowsWhatIsLeft = true
  }

  /// - Parameters:
  ///   - order: What the app has carried out of a look.
  ///   - left: What was asked to exit and did not. It is left to a person from now on, also after the
  ///     app was started again.
  public func didCarryOut(
    _ order: AutomaticCleanup.Order, left: Set<ProcessRecord.Key>
  ) {
    cleanup.didCarryOut(order, left: left)
    if !left.isEmpty { try? store?.leaveToPerson(left) }
  }
}
