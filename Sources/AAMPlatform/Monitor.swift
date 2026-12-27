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

  /// What is Stale by these thresholds. The app finds the same.
  public var findings: [StaleFinding] {
    StalenessRules(thresholds: thresholds).findings(
      in: observation.inventory, memory: memory, now: observation.snapshot.takenAt)
  }
}

/// Looks at the machine with what the store remembers, and remembers what it saw.
///
/// The store is optional and never in the way: when it cannot be read or written, the look
/// works from what it sees alone.
public struct Monitor: Sendable {
  /// How long an ended Session is remembered.
  private static let retention: TimeInterval = 30 * 24 * 3600

  private let observer: Observer
  private let store: Store?
  private let ownUser: UInt32

  /// - Parameter ownUser: The user whose processes are watched.
  public init(observer: Observer = .system(), store: Store?, ownUser: UInt32 = getuid()) {
    self.observer = observer
    self.store = store
    self.ownUser = ownUser
  }

  /// A Monitor of this machine that uses the store in its usual place when it can be opened.
  public static func system() -> Monitor {
    Monitor(store: try? Store(url: Store.defaultURL))
  }

  /// - Parameter previous: The look before this one. With it, usage is measured, and what works
  ///   right now is known to.
  public func look(after previous: Reading? = nil) -> Look {
    var memory = (try? store?.loadMemory()) ?? .empty
    let observation = observer.observe(remembering: memory)
    let snapshot = observation.snapshot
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

  /// The induced load among the processes of an observation.
  public func inducedLoad(in observation: Reading) -> [InducedLoad] {
    observer.inducedLoad(in: observation.snapshot)
  }
}
