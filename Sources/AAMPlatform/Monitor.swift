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
  /// How long to leave the kernel alone before it is asked again whether it has counted on. All
  /// programs share the few fresh answers it gives in a second.
  private static let pause: TimeInterval = 0.25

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

  /// A Monitor of this machine. Without a store it knows only what it sees.
  public static func system(store: Store?) -> Monitor {
    Monitor(SystemParts(), store: store)
  }

  init(_ parts: SystemParts, store: Store?) {
    self.init(
      observer: parts.observer, machine: parts.machine, launchItems: parts.launchItems,
      sockets: parts.sockets, stillness: parts.stillness, signatures: parts.signatures,
      machineRights: parts.machineRights, store: store)
  }

  /// Looks once. What anything uses takes more than one look to tell: see `sample`.
  public func look() -> Look {
    look { _ in nil }
  }

  /// - Parameter measure: Says what was used since the look before, when there was one. It is asked
  ///   right after the processes were listed, so that all it reads is about the same moment.
  private func look(measuring measure: (Snapshot) -> Usage?) -> Look {
    var memory = (try? store?.loadMemory()) ?? .empty
    let snapshot = list()
    let usage = measure(snapshot)
    let observation = observer.observe(
      snapshot, remembering: memory, index: AttributionIndex(memory: memory))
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

  /// Lists the processes.
  ///
  /// Which applications have an icon in the Dock AppKit hears through the run loop of the main
  /// thread, and a command has nobody else who runs that. Without it a server that stays open would
  /// go on with the icons it saw first.
  private func list() -> Snapshot {
    if Thread.isMainThread { RunLoop.main.run(mode: .default, before: Date()) }
    return observer.snapshot()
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
  /// - Parameters:
  ///   - interval: How long to measure, in seconds.
  ///   - patience: How much longer to go on when the kernel has not counted on by then, in
  ///     seconds. Without that there is no telling what the whole Mac did.
  ///   - pid: The process somebody asks about. Who signed its program is found out, so that
  ///     everything odd about it is known. With `.signatures` that is known of all.
  public func sample(
    over interval: TimeInterval, waitingForMachine patience: TimeInterval = 0,
    detail: SampleDetail = [], signatureOf pid: Int32? = nil
  ) -> Sample {
    var builder = SampleBuilder(
      observer: observer, sockets: sockets, stillness: stillness, signatures: signatures,
      machineRights: machineRights, ownUser: ownUser)
    // A list takes a while to make. A process that ends meanwhile is not in it, and all it ever used
    // would pass for what its parent does now. Whoever is in the list before that one is known.
    var meter = UsageMeter(cores: ProcessInfo.processInfo.processorCount)
    _ = meter.measure(list(), ownUser: ownUser)
    var first: MachineCounters?
    _ = look { snapshot in
      first = machine?.counters()
      _ = meter.measure(snapshot, ownUser: ownUser)
      return nil
    }
    Thread.sleep(forTimeInterval: interval)
    if let first, patience > 0 { waitForMachine(since: first, atMost: patience) }
    var load: MachineLoad?
    var facts = MachineFacts()
    let after = look { snapshot in
      let second = machine?.counters()
      load = first.flatMap { first in
        second.flatMap { MachineLoad(previous: first, current: $0) }
      }
      facts = builder.facts(for: snapshot, detail: detail)
      facts.kept = (try? store?.kept(in: snapshot)) ?? []
      return meter.measure(snapshot, ownUser: ownUser)
    }

    let snapshot = after.observation.snapshot
    if detail.contains(.foreignPorts) {
      let reading = Sampler.PendingPorts(snapshot, sockets: facts.sockets, user: ownUser)
      let own = facts.sockets == nil ? Set(snapshot.pids(of: ownUser)) : []
      facts.foreign = sockets?.foreignListeners(besides: own)?.compactMap {
        reading.resolve($0, in: after.observation.tree, user: ownUser)
      }
    }
    let asked = snapshot.processes.first { $0.pid == pid }
    if detail.contains(.signatures), let signatures {
      for path in snapshot.programs { facts.signatures[path] = signatures.read(path) }
    } else if let asked {
      facts.signatures[asked.executablePath] = signature(of: asked)
    }
    // After the processes, so that none of them is younger than the answer.
    facts.launch = launchItems?.state()
    let itsFiles = asked.flatMap { facts.launch?.item(of: $0) }?.places ?? []
    facts.oddities = builder.oddities(
      in: after.observation, launch: facts.launch, index: AttributionIndex(memory: after.memory),
      history: store?.oddityHistory() ?? OddityHistory(),
      signature: { facts.signatures[$0.executablePath] },
      // About the item of another process nothing is said that somebody has to read a file for.
      signatureOfFile: { path in
        detail.contains(.signatures) || itsFiles.contains(path) ? signatures?.read(path) : nil
      })
    facts.slowed =
      store?.slowed(in: after.observation, launch: facts.launch, ownUser: ownUser) ?? []
    return builder.sample(from: after, facts: facts, load: load, detail: detail).sample
  }

  /// Waits until the kernel has counted on since a reading. When programs ask it often, its answers
  /// are up to a second old.
  private func waitForMachine(since first: MachineCounters, atMost patience: TimeInterval) {
    let clock = ContinuousClock()
    let end = clock.now + .seconds(patience)
    while clock.now < end {
      if let now = machine?.counters(), MachineLoad(previous: first, current: now) != nil { return }
      Thread.sleep(forTimeInterval: Self.pause)
    }
  }

  /// Who signed the program of one process. The whole file is read for that. It is worth it for a
  /// process somebody asks about, while a sample with `.signatures` reads those of all.
  ///
  /// Nil as well when nobody knows where the program lies. By its name alone another file would be
  /// read, one that lies in the folder where somebody asks.
  public func signature(of process: ProcessRecord) -> CodeSignature? {
    process.executablePath.hasPrefix("/") ? signatures?.read(process.executablePath) : nil
  }
}
