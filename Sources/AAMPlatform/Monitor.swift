import AAMCore
import Foundation

/// What one look found, with what is remembered after it.
public struct Look: Sendable {
  public let observation: Reading
  public let memory: Memory
  /// What was used since the look before, when there was one.
  public let usage: Usage?
  /// The thresholds for Stale a person chose in the app, or the defaults.
  public let thresholds: StaleThresholds
}

/// Looks at the machine with what the store remembers, and remembers what it saw.
///
/// The store is optional and never in the way: when it cannot be read or written, the look
/// works from what it sees alone.
public struct Monitor: Sendable {
  /// How long an ended Session is remembered.
  private static let retention: TimeInterval = 30 * 24 * 3600

  private let observer: Observer
  private let machine: (any MachineSource)?
  private let launchItems: (any LaunchItemSource)?
  private let sockets: (any SocketSource)?
  private let stillness: (any StillnessSource)?
  private let signatures: (any SignatureSource)?
  private let machineRights: (any MachineRightsSource)?
  private let store: Store?
  private let ownUser: UInt32

  /// - Parameter ownUser: The user whose processes are watched.
  public init(
    observer: Observer = .system(), machine: (any MachineSource)? = nil,
    launchItems: (any LaunchItemSource)? = nil, sockets: (any SocketSource)? = nil,
    stillness: (any StillnessSource)? = nil, signatures: (any SignatureSource)? = nil,
    machineRights: (any MachineRightsSource)? = nil, store: Store?, ownUser: UInt32 = getuid()
  ) {
    self.observer = observer
    self.machine = machine
    self.launchItems = launchItems
    self.sockets = sockets
    self.stillness = stillness
    self.signatures = signatures
    self.machineRights = machineRights
    self.store = store
    self.ownUser = ownUser
  }

  /// A Monitor of this machine. By default it uses the store in its usual place when that can be
  /// opened.
  public static func system(store: Store? = try? Store(url: Store.defaultURL)) -> Monitor {
    Monitor(SystemParts(), store: store)
  }

  init(_ parts: SystemParts, store: Store?) {
    self.init(
      observer: parts.observer, machine: parts.machine, launchItems: parts.launchItems,
      sockets: parts.sockets, stillness: parts.stillness, signatures: parts.signatures,
      machineRights: parts.machineRights, store: store)
  }

  /// - Parameter previous: The look before this one. With it, usage is measured, and what works
  ///   right now is known to.
  public func look(after previous: Reading? = nil) -> Look {
    look(after: previous) { _ in }
  }

  /// - Parameter measure: Done right after the processes were listed, so that both are about the
  ///   same moment.
  private func look(after previous: Reading?, alongside measure: (Snapshot) -> Void) -> Look {
    var memory = (try? store?.loadMemory()) ?? .empty
    let snapshot = observer.snapshot()
    measure(snapshot)
    let observation = observer.observe(
      snapshot, remembering: memory, index: AttributionIndex(memory: memory))
    let usage = previous.map { Usage(previous: $0.snapshot, current: snapshot) }
    memory.absorb(observation)
    memory.forget(sessionsEndedBefore: snapshot.takenAt.addingTimeInterval(-Self.retention))
    // The app watches all the time, so what it saved about activity is worth more than a look.
    try? store?.save(memory, includingActivity: false, now: snapshot.takenAt)
    memory.catchUp(with: snapshot)
    if let usage {
      memory.absorb(usage, in: snapshot, ownUser: ownUser)
    }
    return Look(
      observation: observation, memory: memory, usage: usage,
      thresholds: (try? store?.staleThresholds()) ?? StaleThresholds())
  }

  /// What is Stale by the thresholds a person chose in the app. It waits for launchd to say what
  /// it runs.
  public func findings(in look: Look) -> [StaleFinding] {
    StalenessRules(ownUser: ownUser, thresholds: look.thresholds).findings(
      in: look.observation, memory: look.memory, launch: launchItems?.state(),
      now: look.observation.snapshot.takenAt)
  }

  /// Looks twice and says everything there is to say about the time between.
  ///
  /// It waits for whatever was asked for. Only one look is worth having here, while the app has
  /// the next one a moment later.
  ///
  /// - Parameter interval: How long to measure, in seconds.
  public func sample(over interval: TimeInterval, detail: SampleDetail = []) -> Sample {
    var builder = SampleBuilder(
      observer: observer, sockets: sockets, stillness: stillness, signatures: signatures,
      machineRights: machineRights, ownUser: ownUser)
    var first: MachineCounters?
    let before = look(after: nil) { _ in first = machine?.counters() }
    Thread.sleep(forTimeInterval: interval)
    var load: MachineLoad?
    var facts = MachineFacts()
    let after = look(after: before.observation) { snapshot in
      let second = machine?.counters()
      load = first.flatMap { first in
        second.flatMap { MachineLoad(previous: first, current: $0) }
      }
      facts = builder.facts(for: snapshot, detail: detail)
      facts.kept = (try? store?.kept(in: snapshot)) ?? []
    }

    let snapshot = after.observation.snapshot
    if detail.contains(.foreignPorts) {
      facts.foreign = sockets?.foreignListeners(besides: Set(snapshot.pids(of: ownUser)))
    }
    if detail.contains(.signatures), let signatures {
      for path in snapshot.programs { facts.signatures[path] = signatures.read(path) }
    }
    // After the processes, so that none of them is younger than the answer.
    facts.launch = launchItems?.state()
    return builder.sample(from: after, facts: facts, load: load, detail: detail).sample
  }

  /// The induced load among the processes of an observation.
  public func inducedLoad(in observation: Reading) -> [InducedLoad] {
    observer.inducedLoad(in: observation.snapshot)
  }
}
