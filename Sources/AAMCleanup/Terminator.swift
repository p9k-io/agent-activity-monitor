import AAMCore
import AAMPlatform
import Darwin
import Foundation

/// What became of the processes a Cleanup was asked to end.
public struct CleanupResult: Sendable, Equatable {
  /// Exited after being asked to.
  public var ended: [ProcessRecord.Key] = []
  /// Did not exit in time and were ended by force.
  public var endedByForce: [ProcessRecord.Key] = []
  /// Still running after everything.
  public var survived: [ProcessRecord.Key] = []
  /// Left alone, with the reason.
  public var refused: [CleanupPlan.Refusal] = []

  public init() {}

  /// Whatever goes on, because it did not exit or because nobody touched it.
  public var left: Set<ProcessRecord.Key> {
    Set(survived + refused.filter { !$0.reason.isOver }.map(\.process))
  }

  /// The same in numbers, as it is recorded with a Cleanup request.
  public var outcome: CleanupRequest.Outcome {
    CleanupRequest.Outcome(
      ended: ended.count, endedByForce: endedByForce.count, survived: survived.count,
      refused: refused.count)
  }
}

/// Ends processes: asks them to exit, waits, and ends by force what is still there. Applications
/// are asked to quit the way a person does it, and never forced.
///
/// This module is the only code that acts on somebody else's process, and only the app links it.
/// It must be called only for what a person has agreed to.
public struct Terminator: Sendable {
  /// How long a process ended by force is waited for, and one that ends with its application.
  private static let patience: Duration = .seconds(2)

  /// How long a process has to exit after being asked to, before it is ended by force.
  public let grace: Duration
  private let source: SystemProcessSource
  private let protected: Set<Int32>
  private let onlyEnd: OnlyEnd
  private let signals: Signals
  private let quitter: ApplicationQuitter
  private let patienceWithApplications: Duration

  /// - Parameters:
  ///   - grace: How long a process has to exit after being asked to.
  ///   - protected: Processes never to end, besides every copy of the app and what it runs in.
  ///     By default the current process and those above it.
  public init(
    source: SystemProcessSource,
    grace: Duration = CleanupProposal.patience,
    protected: Set<Int32>? = nil
  ) {
    self.init(
      source: source, grace: grace, protected: protected, onlyEnd: OnlyEnd(), signals: Signals(),
      quitter: ApplicationQuitter(source: source),
      patienceWithApplications: ApplicationQuitter.patience)
  }

  init(
    source: SystemProcessSource, grace: Duration, protected: Set<Int32>?, onlyEnd: OnlyEnd,
    signals: Signals, quitter: ApplicationQuitter, patienceWithApplications: Duration
  ) {
    self.source = source
    self.grace = grace
    self.protected = protected ?? Self.selfAndAncestors()
    self.onlyEnd = onlyEnd
    self.signals = signals
    self.quitter = quitter
    self.patienceWithApplications = patienceWithApplications
  }

  /// Carries out what a person has confirmed, and tells of everything they were shown what
  /// became of it.
  @concurrent
  public func carryOut(_ confirmed: CleanupProposal) async -> CleanupResult {
    guard confirmed.means == .endProcesses else { return CleanupResult() }
    return await end(
      confirmed.targets.map(\.id), asking: confirmed.applications,
      leaving: confirmed.leftToApplications.map(\.key))
  }

  /// Ends exactly the processes given, and nothing they started since: a person confirmed a
  /// list, and that list is all that may be ended. What has gone, changed hands or may not be
  /// ended any more is left out.
  ///
  /// - Parameter byForce: Whether what does not exit in time is ended by force. An application
  ///   never is.
  @concurrent
  public func end(_ keys: [ProcessRecord.Key], byForce: Bool = true) async -> CleanupResult {
    await end(keys, asking: [], leaving: [], byForce: byForce)
  }

  /// Whether something is an application can change until the last moment, and what a person was
  /// told does not.
  ///
  /// - Parameters:
  ///   - applications: What they were told is only asked to quit.
  ///   - companions: What they were told ends with these applications and gets no signal.
  func end(
    _ keys: [ProcessRecord.Key], asking applications: [ProcessRecord.Key],
    leaving companions: [ProcessRecord.Key], byForce: Bool = true
  ) async -> CleanupResult {
    let running = ProcessTree(source.snapshot(refreshingOtherUsers: false).processes)
    let steps = decide(keys, asking: applications, leaving: companions, in: running)
    var result = CleanupResult()
    result.refused = steps.refused

    // They go first. One of them may ask a person something, and needs what it was started with.
    result.survived = await quit(steps.asked, in: running)
    result.ended = steps.asked.filter { !result.survived.contains($0) }
    let hasOneQuit = !result.ended.isEmpty

    for key in steps.signalled { signals.send(SIGTERM, to: key) }
    var stubborn = await Signals.waitForExit(of: steps.signalled, upTo: grace)
    result.ended += steps.signalled.filter { !stubborn.contains($0) }
    if byForce {
      let forced = stubborn
      for key in forced { signals.send(SIGKILL, to: key) }
      stubborn = await Signals.waitForExit(of: forced, upTo: Self.patience)
      result.endedByForce = forced.filter { !stubborn.contains($0) }
    }
    result.survived += stubborn

    // An application ends what it has started by itself.
    let staying = await Signals.waitForExit(
      of: steps.left, upTo: hasOneQuit ? Self.patience : .zero)
    result.ended += steps.left.filter { !staying.contains($0) }
    result.survived += staying
    return result
  }

  /// What is done with whom.
  private struct Steps {
    /// Applications to be asked to quit.
    var asked: [ProcessRecord.Key] = []
    /// What gets a signal, each process before those it started.
    var signalled: [ProcessRecord.Key] = []
    /// What ends with an application, or stays with it.
    var left: [ProcessRecord.Key] = []
    var refused: [CleanupPlan.Refusal] = []
  }

  /// Decides all of it before anything is sent.
  private func decide(
    _ keys: [ProcessRecord.Key], asking applications: [ProcessRecord.Key],
    leaving companions: [ProcessRecord.Key], in running: ProcessTree
  ) -> Steps {
    let planner = CleanupPlanner(ownUser: getuid(), protectingAppIn: running, and: protected)
    var steps = Steps()

    // A plan has all that an application takes along. Of that, too, only what was given counts,
    // and only what may be ended.
    func allowed(_ keys: [ProcessRecord.Key], by plan: CleanupPlan) -> [ProcessRecord.Key] {
      steps.refused += plan.refused
      let given = Set(keys).subtracting(plan.refused.map(\.process))
      return plan.ending.filter { given.contains($0.key) }.compactMap { process in
        if onlyEnd.allows(process) { return process.key }
        steps.refused.append(.init(process: process.key, reason: .notAllowedHere))
        return nil
      }
    }

    // Two plans, because the system counts an engine below what it was once started from. Below
    // an application a person knows of there may be something they have agreed to end.
    let known = planner.plan(for: applications, in: running, includingDescendants: false)
    steps.asked = allowed(applications, by: known)
    let plan = planner.plan(for: keys, in: running, includingDescendants: false)
    let below = Set(plan.leftToApplications.map(\.key))
    for key in allowed(keys, by: plan) {
      if below.contains(key) {
        steps.left.append(key)
      } else if plan.applications.contains(key) {
        steps.asked.append(key)
      } else {
        steps.signalled.append(key)
      }
    }
    for key in companions {
      if Signals.isRunning(key) {
        steps.left.append(key)
      } else {
        steps.refused.append(.init(process: key, reason: .gone))
      }
    }
    return steps
  }

  /// Asks all of them at once, because each may take its time. Returns those that stay.
  private func quit(
    _ applications: [ProcessRecord.Key], in running: ProcessTree
  ) async -> [ProcessRecord.Key] {
    let staying = await withTaskGroup(of: ProcessRecord.Key?.self) { group in
      for key in applications {
        group.addTask {
          let hasQuit = await quitter.quit(key, in: running, patience: patienceWithApplications)
          return hasQuit ? nil : key
        }
      }
      return await group.reduce(into: Set()) { staying, key in
        if let key { staying.insert(key) }
      }
    }
    return applications.filter(staying.contains)
  }

  /// The current process and those above it.
  static func selfAndAncestors() -> Set<Int32> {
    var protected: Set<Int32> = []
    var next: Int32? = getpid()
    while let pid = next, pid > 1, protected.insert(pid).inserted {
      next = KernelProcessTable.process(pid)?.parentPID
    }
    return protected
  }
}
