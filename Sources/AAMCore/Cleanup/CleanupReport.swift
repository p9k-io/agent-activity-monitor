import Foundation

/// What became of a Cleanup a person has confirmed.
public struct CleanupReport: Sendable, Equatable, FinishedCleanup {
  /// An application that was asked to quit.
  public struct Application: Sendable, Equatable, Identifiable {
    /// Its main process.
    public let id: ProcessRecord.Key
    /// What a person knows it by.
    public let name: String
    /// The main process with everything it has started, the nearest first. macOS may take any of
    /// them for the application.
    public let processes: [ProcessRecord.Key]
    /// Whether it stops containers before it quits.
    let stopsContainers: Bool
    public fileprivate(set) var hasQuit = false
    /// The memory of what has ended with it. Nil when the report has more to tell than of this
    /// application, and says it for all of them together.
    var heldBytes: UInt64?
  }

  /// Something the ended processes have started that nobody had seen when they said yes.
  public struct Newcomer: Sendable, Equatable, Identifiable {
    public let id: ProcessRecord.Key
    public let name: String
  }

  /// How long after the last process has ended the memory in use is measured again. macOS needs a
  /// moment to take back what they held.
  public static let settling = Duration.seconds(2)

  /// What was carried out.
  public let confirmed: CleanupProposal
  /// When it was over.
  public let endedAt: Date
  /// The memory in use on this Mac when the person said yes. Nil when macOS did not say.
  public let usedBefore: UInt64?
  /// The same when it was over. Nil until somebody has measured it.
  public var usedAfter: UInt64?
  /// What still runs although nobody was asked about it. It ends only when a person wants that.
  public private(set) var startedMeanwhile: [Newcomer]
  /// How to reopen the Sessions that are closed by now. One that only ran in what has ended can go
  /// on all the same, or close a moment later.
  public private(set) var resume: [CleanupProposal.Resume]

  private let asked: [Application]
  var exits: CleanupExits
  private let endedByForce: Set<ProcessRecord.Key>
  private let leftAlone: Set<ProcessRecord.Key>
  /// Whether the tool that shuts down simulators has done so.
  let hasShutDown: Bool

  /// - Parameters:
  ///   - confirmed: What was carried out.
  ///   - shown: What was on show when the person said yes.
  ///   - reading: The look on confirmation. `confirmed` was made from it.
  ///   - ended: Whoever is known to have exited.
  ///   - refused: What nobody touched after all, with the reason.
  ///   - hasShutDown: What the tool has said that shuts down simulators. It names nobody.
  ///   - after: What runs now that it is over. Whoever does not is taken for ended.
  ///   - usedBefore: The memory in use on this Mac at the look on confirmation.
  public init(
    of confirmed: CleanupProposal, shown: CleanupProposal, confirming reading: Reading,
    facts: MachineFacts, ended: [ProcessRecord.Key], endedByForce: [ProcessRecord.Key],
    refused: [CleanupPlan.Refusal], hasShutDown: Bool = false, after: Snapshot,
    usedBefore: UInt64?, catalog: ProgramCatalog = .standard
  ) {
    self.confirmed = confirmed
    endedAt = after.takenAt
    self.usedBefore = usedBefore
    self.hasShutDown = hasShutDown
    self.endedByForce = Set(endedByForce)
    leftAlone = Set(refused.filter { !$0.reason.isOver }.map(\.process))
    exits = CleanupExits(
      exited: Set(ended),
      running: Set(confirmed.ending.map(\.id)).subtracting(ended).subtracting(endedByForce)
        .subtracting(refused.map(\.process)))

    let names = ProcessNames(inducedLoad: facts.inducedLoad, catalog: catalog)
    let untouched = Set(refused.map(\.process))
    asked = confirmed.ending.filter {
      confirmed.applications.contains($0.id) && !untouched.contains($0.id)
    }.map { main in
      let below = reading.tree.descendants(of: main.process.pid).sorted {
        reading.tree.ancestors(of: $0.pid).count < reading.tree.ancestors(of: $1.pid).count
      }
      return Application(
        id: main.id, name: names.program(of: main.process).name,
        processes: [main.id] + below.map(\.key),
        stopsContainers: confirmed.stoppingContainers.contains(main.id))
    }
    startedMeanwhile = Aftermath.startedMeanwhile(shown: shown, confirming: reading, after: after)
      .map { Newcomer(id: $0.key, name: names.program(of: $0).name) }
    resume = confirmed.resume
    follow(after)
  }

  /// Goes by what runs now. An application can still quit once a person has answered it, and
  /// whatever was started meanwhile can end by itself. Whoever has started since then does not
  /// matter here.
  ///
  /// - Parameter others: What another Cleanup is ending right now.
  /// - Returns: Whether more of what was to end has done so. Then there is more to write down, and
  ///   the memory in use has to be measured again.
  @discardableResult
  public mutating func follow(
    _ snapshot: Snapshot, besides others: Set<ProcessRecord.Key> = []
  ) -> Bool {
    guard let still = snapshot.stillRunning else { return false }
    startedMeanwhile.removeAll { !still.contains($0.id) }
    resume = confirmed.resume.filter { still.isDisjoint(with: $0.windows) }
    return exits.follow(still, besides: others)
  }

  // MARK: Writing it down

  /// The entry for the journal. Nil when nothing has ended.
  public func record(id: CleanupRecord.ID) -> CleanupRecord? {
    let ended = ended
    guard !ended.isEmpty else { return nil }
    return CleanupRecord(
      id: id, at: endedAt, cause: confirmed.request.map { .request($0.id) } ?? .person,
      things: things, ended: ended, outcome: outcome, usedBefore: usedBefore,
      usedAfter: usedAfter)
  }

  /// The Cleanup request it answers, the way it is from now on. Nil when it answers none.
  public var request: CleanupRequest? {
    confirmed.request?.done(at: endedAt, with: outcome)
  }

  // MARK: What it comes to

  private var exited: Set<ProcessRecord.Key> { exits.exited }
  /// What was to end and still runs.
  private var running: Set<ProcessRecord.Key> { exits.running }

  /// Whatever has ended because of the Cleanup, as it was at the look on confirmation.
  public var ended: [ProcessRecord] {
    confirmed.ending.map(\.process).filter {
      exited.contains($0.key) || endedByForce.contains($0.key)
    }
  }

  /// The memory it held.
  public var heldBytes: UInt64 { ended.reduce(0) { $0 + $1.memoryBytes } }

  /// How many findings, Sessions or trees are gone. One of which something still runs is not.
  public var things: Int { gone.count }

  var gone: [Set<ProcessRecord.Key>] {
    let ended = exited.union(endedByForce)
    let left = running.union(leftAlone)
    return confirmed.things.filter { !$0.isDisjoint(with: ended) && $0.isDisjoint(with: left) }
  }

  /// The same in numbers of processes. Whoever had ended by themselves is not among them.
  public var outcome: CleanupRequest.Outcome {
    CleanupRequest.Outcome(
      ended: exited.count, endedByForce: endedByForce.count, survived: running.count,
      refused: leftAlone.count)
  }

  /// Whether there was nothing left to do: all of it had ended before anybody got to it.
  public var didNothing: Bool {
    !hasShutDown && exited.isEmpty && endedByForce.isEmpty && running.isEmpty && leftAlone.isEmpty
  }

  /// The applications that were asked to quit.
  public var applications: [Application] {
    asked.map { application in
      var application = application
      application.hasQuit = !running.contains(application.id)
      if isAboutOneApplication { application.heldBytes = heldBytes }
      return application
    }
  }

  /// Whether nothing but one application was to end. Then what became of that says it all.
  var isAboutOneApplication: Bool { asked.count == 1 && confirmed.targets.isEmpty }

  /// What still runs and has nothing to do with an application that does.
  var runningByItself: Int {
    guard asked.contains(where: { running.contains($0.id) }) else { return running.count }
    let ofApplications = confirmed.applications + confirmed.leftToApplications.map(\.key)
    return running.subtracting(ofApplications).count
  }
}

extension CleanupPlan.Reason {
  /// Whether there was nothing left to end, and nobody was spared.
  public var isOver: Bool {
    switch self {
    case .gone, .zombie: true
    case .notYours, .protected, .unattributed, .sharedEngine, .notAllowedHere: false
    }
  }
}
