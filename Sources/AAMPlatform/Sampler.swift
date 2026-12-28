import AAMCore
import Foundation

/// A process source that can be told to leave out its expensive part.
public protocol SamplingSource: ProcessSource {
  /// - Parameter refreshingOtherUsers: When false, what is known about other users' processes
  ///   is carried over from the last time it was asked for.
  func snapshot(refreshingOtherUsers: Bool) -> Snapshot
}

extension SystemProcessSource: SamplingSource {}

/// Everything one look of the Sampler found.
public struct Sample: Sendable {
  public let observation: Reading
  public let usage: Usage
  public let memory: Memory
  /// Everything that runs, as things a person knows. In no particular order.
  public let groups: [LoadGroup]
  public let culprits: [TrackedCulprit]
  public let inducedLoad: [InducedLoad]
  public let findings: [StaleFinding]
  /// What the whole Mac did since the look before. Nil on the first look, and when the system
  /// does not tell.
  public let machine: MachineLoad?
  /// What the whole Mac did in the last ten minutes, the oldest first and `machine` last.
  public let recent: [MachineLoad]
  /// CPU use of the whole Mac that none of the groups accounts for, in percent of one core. Like
  /// the two below, it is zero when nothing is known about the whole Mac.
  public let untracedCPU: Double
  /// The same for the memory that programs and the system hold, in bytes.
  public let untracedMemory: Double
  /// The same for the disk, in bytes read and written a second.
  public let untracedDisk: Double
  /// Nil when the Mac is not overloaded.
  public let overload: Overload?

  public init(
    observation: Reading, usage: Usage, memory: Memory, groups: [LoadGroup],
    culprits: [TrackedCulprit], inducedLoad: [InducedLoad], findings: [StaleFinding],
    machine: MachineLoad?, recent: [MachineLoad], overload: Overload?
  ) {
    self.observation = observation
    self.usage = usage
    self.memory = memory
    self.groups = groups
    self.culprits = culprits
    self.inducedLoad = inducedLoad
    self.findings = findings
    self.machine = machine
    self.recent = recent
    self.overload = overload
    untracedCPU = machine?.untraced(.cpu, besides: groups) ?? 0
    untracedMemory = machine?.untraced(.memory, besides: groups) ?? 0
    untracedDisk = machine?.untraced(.disk, besides: groups) ?? 0
  }

  public var takenAt: Date { observation.snapshot.takenAt }
}

/// Looks at the machine again and again, measuring what each process used from one look to the
/// next and remembering what it saw.
///
/// It is built to run all the time: the current user's processes are looked at on every tick,
/// everyone else's only on every few, and what is remembered is written to the store now and
/// then instead of every time.
public actor Sampler {
  public struct Settings: Sendable, Equatable {
    public var thresholds: StaleThresholds
    /// CPU use, in percent of one core, from which something counts as a Culprit.
    public var culpritThreshold: Double

    public init(thresholds: StaleThresholds = StaleThresholds(), culpritThreshold: Double = 25) {
      self.thresholds = thresholds
      self.culpritThreshold = culpritThreshold
    }
  }

  /// How long an ended Session, history and decided Cleanup requests are kept.
  private static let retention: TimeInterval = 30 * 24 * 3600
  /// How long the load of the whole Mac is kept to show how it went.
  private static let recentSpan: TimeInterval = 600

  private let source: any SamplingSource
  private let observer: Observer
  private let machine: (any MachineSource)?
  private let launchItems: (any LaunchItemSource)?
  private let store: Store?
  private let ownUser: UInt32
  private let refreshOthersEvery: Int

  private var settings: Settings
  private var memory: Memory
  /// What attribution looks up in `memory`.
  private var index = AttributionIndex(memory: .empty)
  private var meter = UsageMeter(cores: ProcessInfo.processInfo.processorCount)
  private var activityWatch = ActivityWatch()
  private var catalog = ProgramCatalog.standard
  private var tracker = CulpritTracker()
  private var overloads = OverloadDetector()
  private var history = HistoryRecorder()
  private var ticks = 0
  /// The look before.
  private var last: Snapshot?
  /// The latest figures of the whole Mac.
  private var lastCounters: MachineCounters?
  private var recent: [MachineLoad] = []
  /// What launchd runs, as far as it is known. Nil until launchd has given an answer.
  private(set) var launch: LaunchState?

  /// The last minutes before a Mac freezes are the ones history is there for.
  private var historyIsDue = Recurrence(every: .seconds(60))
  /// What is remembered is only read by the command line tool and at the next start.
  private var savingIsDue = Recurrence(every: .seconds(180))
  private var pruningIsDue = Recurrence(every: .seconds(3 * 3600))

  /// - Parameters:
  ///   - machine: Where the figures of the whole Mac come from. Without it only processes are
  ///     measured.
  ///   - launchItems: Where it comes from what launchd runs.
  ///   - ownUser: The user whose processes are measured on every tick.
  ///   - refreshOthersEvery: Other users' processes are asked about on every this-many-th tick.
  public init(
    source: any SamplingSource,
    observer: Observer,
    machine: (any MachineSource)? = nil,
    launchItems: (any LaunchItemSource)? = nil,
    store: Store?,
    settings: Settings = Settings(),
    ownUser: UInt32 = getuid(),
    refreshOthersEvery: Int = 6
  ) {
    self.source = source
    self.observer = observer
    self.machine = machine
    self.launchItems = launchItems
    self.store = store
    self.settings = settings
    self.ownUser = ownUser
    self.refreshOthersEvery = max(1, refreshOthersEvery)
    memory = (try? store?.loadMemory()) ?? .empty
  }

  /// A Sampler of this machine. By default it keeps what it remembers in the store in its
  /// usual place.
  public static func system(store: Store? = try? Store(url: Store.defaultURL)) -> Sampler {
    let parts = SystemParts()
    return Sampler(
      source: parts.source, observer: parts.observer, machine: parts.machine,
      launchItems: parts.launchItems, store: store)
  }

  /// - Parameter settings: What a person chose. The thresholds for Stale go to the store, so that
  ///   the command line tool finds the same as the app.
  public func update(_ settings: Settings) {
    self.settings = settings
    try? store?.save(settings.thresholds)
  }

  /// Takes one look.
  public func tick() -> Sample {
    let refreshing = ticks % refreshOthersEvery == 0
    ticks += 1

    let snapshot = source.snapshot(refreshingOtherUsers: refreshing)
    let now = snapshot.takenAt
    // Right after the processes, so that both are measured over the same time.
    let load = measureMachine(at: now)
    // Most looks find the Sessions of the look before, and building an index takes longer than
    // the look itself.
    if index.revision != memory.sessionsRevision {
      index = AttributionIndex(memory: memory)
    }
    let observation = observer.observe(snapshot, remembering: memory, index: index)
    // Between two refreshes nothing new is known about everyone else's processes.
    let usage =
      meter.measure(snapshot) { refreshing || $0.userID == ownUser } ?? Usage([:])

    memory.absorb(observation)
    followActivity(in: snapshot, usage: usage)
    if let last {
      history.record(
        observation.inventory, usage: usage,
        elapsed: (snapshot.awake - last.awake) / .seconds(1), at: now)
    }
    last = snapshot
    if savingIsDue.now(at: snapshot.awake) {
      saveMemory()
      // Right after a save, when the store knows every process the app does.
      if pruningIsDue.now(at: snapshot.awake) {
        let limit = now.addingTimeInterval(-Self.retention)
        try? store?.prune(before: limit)
        memory.forget(sessionsEndedBefore: limit)
      }
    }
    if historyIsDue.now(at: snapshot.awake) {
      saveHistory()
    }

    let inducedLoad = observer.inducedLoad(in: snapshot)
    catalog.learn(snapshot.processes)
    let ranker = CulpritRanker(threshold: settings.culpritThreshold)
    let groups = ranker.groups(
      in: observation.inventory, usage: usage, inducedLoad: inducedLoad, memory: memory,
      catalog: catalog)
    if let load {
      let programs = ranker.programs(
        in: observation.inventory, usage: usage, inducedLoad: inducedLoad, catalog: catalog)
      overloads.update(load, programs: programs)
    }
    return Sample(
      observation: observation,
      usage: usage,
      memory: memory,
      groups: groups,
      culprits: tracker.track(ranker.culprits(among: groups), at: now),
      inducedLoad: inducedLoad,
      findings: StalenessRules(thresholds: settings.thresholds)
        .findings(in: observation, memory: memory, now: now),
      machine: load,
      recent: recent,
      overload: overloads.current)
  }

  /// Remembers which processes of the user worked. The time in which the app did not run is
  /// judged at the first look, before anything is watched anew.
  private func followActivity(in snapshot: Snapshot, usage: Usage) {
    if last == nil {
      memory.catchUp(with: snapshot)
    }
    memory.watch(snapshot, after: last?.takenAt, ownUser: ownUser)
    if let last, let window = activityWatch.add(usage, from: last, to: snapshot) {
      memory.absorb(window, in: snapshot, ownUser: ownUser)
    }
  }

  /// Measures what the whole Mac did since its figures were read the last time, and lets go of
  /// what is not from the last ten minutes. The clock decides that, so a night asleep leaves
  /// nothing of the evening.
  private func measureMachine(at now: Date) -> MachineLoad? {
    // Below zero is what a clock that was set back since has put in the future.
    recent.removeAll { !(0..<Self.recentSpan).contains(now.timeIntervalSince($0.takenAt)) }
    guard let counters = machine?.counters() else { return nil }
    let load = lastCounters.flatMap { MachineLoad(previous: $0, current: counters) }
    lastCounters = counters
    if let load { recent.append(load) }
    return load
  }

  /// Asks launchd what it runs. When it gives no answer the last one stays. Without it, whatever
  /// launchd runs would look like something that was left behind.
  func readLaunchItems() {
    launch = launchItems?.state() ?? launch
  }

  /// Writes what is remembered to the store now, as before the app quits.
  public func flush() {
    saveMemory()
    saveHistory()
  }

  private func saveMemory() {
    guard let last else { return }
    try? store?.save(memory, now: last.takenAt)
  }

  private func saveHistory() {
    // Taken out first: without a store it would otherwise pile up for as long as the app runs.
    let buckets = history.drain()
    try? store?.record(buckets)
  }

  /// How many minutes of history wait to be written.
  public var historyBacklog: Int { history.count }
}

/// Tells when it is time again for something that is done now and then. Looks are 3 or 10 seconds
/// apart, so the time the Mac was awake decides, and not how many there were.
private struct Recurrence {
  private let interval: Duration
  private var last: Duration?

  init(every interval: Duration) {
    self.interval = interval
  }

  /// True the first time, and then whenever the interval has passed since it last was.
  mutating func now(at awake: Duration) -> Bool {
    if let last, awake - last < interval { return false }
    last = awake
    return true
  }
}
