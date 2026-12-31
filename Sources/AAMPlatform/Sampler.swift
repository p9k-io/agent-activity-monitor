import AAMCore
import Foundation

/// A process source that can be told to leave out its expensive part.
public protocol SamplingSource: ProcessSource {
  /// - Parameter refreshingOtherUsers: When false, what is known about other users' processes
  ///   is carried over from the last time it was asked for.
  func snapshot(refreshingOtherUsers: Bool) -> Snapshot
}

extension SystemProcessSource: SamplingSource {}

/// Looks at the machine again and again, measuring what each process used from one look to the
/// next and remembering what it saw.
///
/// It is built to run all the time: the current user's processes are looked at on every tick,
/// everyone else's only on every few, and what is remembered is written to the store now and
/// then instead of every time.
public actor Sampler {
  public struct Settings: Sendable, Equatable {
    public var thresholds: StaleThresholds
    /// What is cleaned up without asking each time.
    public var cleanupRules: CleanupRules
    /// Whether macOS shows what the app has to say. Until it does, no rule ends anything.
    public var canNotify: Bool

    public init(
      thresholds: StaleThresholds = StaleThresholds(),
      cleanupRules: CleanupRules = CleanupRules(), canNotify: Bool = false
    ) {
      self.thresholds = thresholds
      self.cleanupRules = cleanupRules
      self.canNotify = canNotify
    }
  }

  /// What may take seconds. No look waits for it. They all go by what is known already, and what
  /// is found out is there for the next one.
  private enum Errand {
    case launchItems, foreignPorts, signatures
  }

  /// How many files are read for their signatures after one look.
  private static let filesPerLook = 20
  /// How long an ended Session, history and decided Cleanup requests are kept.
  private static let retention: TimeInterval = 30 * 24 * 3600

  private let source: any SamplingSource
  private let observer: Observer
  private let machine: (any MachineSource)?
  private let launchItems: (any LaunchItemSource)?
  private let sockets: (any SocketSource)?
  private let signatures: (any SignatureSource)?
  let store: Store?
  let ownUser: UInt32
  private let refreshOthersEvery: Int

  private(set) var settings: Settings
  private var memory: Memory
  /// What attribution looks up in `memory`.
  private var index = AttributionIndex(memory: .empty)
  private var meter = UsageMeter(cores: ProcessInfo.processInfo.processorCount)
  private var activityWatch = ActivityWatch()
  /// Remember a restart until a write succeeds. By then uptime may have caught up again.
  private var needsActivityReset = false
  private(set) var builder: SampleBuilder
  var cleanup = AutomaticCleanup()
  /// Whether the rules know what did not exit when an earlier run of the app has asked it to.
  var knowsWhatIsLeft = false
  var followers = KeptFollowers()
  var oddities = OddityMemory()
  var slowdowns = SlowdownWatch()
  var history = HistoryRecorder()
  var programHistory = ProgramHistory()
  /// Kept with the minute until the store accepts it, even if the next look has no counters.
  var pendingObservation: SeenOverload?
  private var ticks = 0
  /// The look before.
  private(set) var last: Snapshot?
  /// The latest figures of the whole Mac.
  private var lastCounters: MachineCounters?
  /// What launchd runs, as far as it is known. Nil until launchd has given an answer.
  private(set) var launch: LaunchState?
  /// The ports of other users, as they were when somebody looked at them the last time.
  private var foreign: [ForeignListener]?
  /// Consecutive answers may still name the same opener long after its number was reused.
  /// Only a successful reading without the port clears that doubt.
  private var previousOpeners: [Int32: [UInt16: PreviousListener]] = [:]
  private var lastSeen: [ForeignListener] = []

  struct PreviousListener {
    let answer: ForeignListener
    let identityAtReading: ForeignListener.Opener
    let process: ProcessRecord.Key?
  }

  /// A server can start and end while nettop runs. A port number from any of those looks
  /// is a reason for doubt, never proof that two listeners were the same.
  struct PendingPorts {
    private let initial: [Int32: ProcessRecord.Key]
    private var own: Set<Int32> = []
    private var observed: [UInt16: Reach] = [:]

    init(_ snapshot: Snapshot, sockets: SocketTable?, user: UInt32) {
      initial = Dictionary(
        snapshot.processes.map { ($0.pid, $0.key) }, uniquingKeysWith: { a, _ in a })
      record(snapshot, sockets: sockets, user: user)
    }

    mutating func record(_ snapshot: Snapshot, sockets: SocketTable?, user: UInt32) {
      for process in snapshot.processes
      where process.userID == user && sockets?.unreadable.contains(process.pid) != true {
        own.insert(process.pid)
      }
      for listener in sockets?.listeners ?? [] {
        observed[listener.port] = max(observed[listener.port] ?? .thisMac, listener.reach)
      }
    }

    func resolve(
      _ listener: ForeignListener, in tree: ProcessTree, user: UInt32,
      previous: PreviousListener? = nil, delayed: Bool = false
    ) -> ForeignListener {
      let pid = listener.pid
      let process = tree.process(pid)
      var result = listener
      result.opener = .missing
      if let process, process.key == initial[pid], process.userID != user,
        !own.contains(pid), process.name == listener.name, listener.matches(process.key),
        listener.userAtReading == nil || listener.userAtReading == process.userID,
        previous == nil || previous?.answer.opener == .found(process.key)
      {
        result.opener = .found(process.key)
        return result
      }
      // The port may have closed, changed hands or been opened again. Only the current
      // socket table can hide a duplicate, and only for as long as it covers the reply.
      let repeated =
        previous.map {
          $0.answer.name == listener.name && $0.answer.reach == listener.reach
            && $0.identityAtReading == listener.opener
            && $0.answer.userAtReading == listener.userAtReading
            && $0.process == initial[pid] && $0.process == process?.key
        } ?? false
      let changed = initial[pid] != nil && initial[pid] != process?.key
      let uncertain = own.contains(pid) || listener.userAtReading == user || changed
      // A local socket can cast doubt on the first reading, but it cannot explain
      // repeated network reach. That settles the reach alone, never the opener.
      let widest = observed[listener.port]
      let covered = widest.map { $0 >= listener.reach } ?? false
      result.isLastSeen = delayed && (covered || (!repeated && (uncertain || widest != nil)))
      return result
    }
  }
  private var pendingPorts: PendingPorts?
  /// Whether somebody looks at them right now.
  private var foreignIsWanted = false
  /// Whether that is answered since they do, if only with that nobody can tell.
  private var foreignIsAnswered = false
  /// What goes on beside the looks right now.
  private var errands: [Errand: Task<Void, Never>] = [:]

  /// The last minutes before a Mac freezes are the ones history is there for.
  var historyIsDue = Recurrence(every: .seconds(60))
  /// How often in a row the store could not take any history.
  var historyRefusals = 0
  /// What is remembered is only read by the command line tool and at the next start.
  private var savingIsDue = Recurrence(every: .seconds(180))
  private var pruningIsDue = Recurrence(every: .seconds(3 * 3600))
  /// Background items hardly ever change. Whoever shows them wants to know sooner.
  private var launchIsDue = Recurrence(every: .seconds(3600))
  private var foreignIsDue = Recurrence(every: .seconds(30))

  /// - Parameters:
  ///   - machine: Where the figures of the whole Mac come from. Without it only processes are
  ///     measured.
  ///   - launchItems: Where it comes from what launchd runs.
  ///   - sockets: Where it comes from who is connected with whom.
  ///   - stillness: Where it comes from who keeps the Mac awake.
  ///   - signatures: Where it comes from who signed a program.
  ///   - machineRights: Where it comes from who may run virtual machines.
  ///   - ownUser: The user whose processes are measured on every tick.
  ///   - refreshOthersEvery: Other users' processes are asked about on every this-many-th tick.
  public init(
    source: any SamplingSource,
    observer: Observer,
    machine: (any MachineSource)? = nil,
    launchItems: (any LaunchItemSource)? = nil,
    sockets: (any SocketSource)? = nil,
    stillness: (any StillnessSource)? = nil,
    signatures: (any SignatureSource)? = nil,
    machineRights: (any MachineRightsSource)? = nil,
    store: Store?,
    settings: Settings = Settings(),
    ownUser: UInt32 = getuid(),
    refreshOthersEvery: Int = 6
  ) {
    self.source = source
    self.observer = observer
    self.machine = machine
    self.launchItems = launchItems
    self.sockets = sockets
    self.signatures = signatures
    self.store = store
    self.settings = settings
    self.ownUser = ownUser
    self.refreshOthersEvery = max(1, refreshOthersEvery)
    memory = (try? store?.loadMemory()) ?? .empty
    builder = SampleBuilder(
      observer: observer, sockets: sockets, stillness: stillness, signatures: signatures,
      machineRights: machineRights, ownUser: ownUser)
  }

  /// A Sampler of this machine. Without a store it forgets everything when the app quits.
  public static func system(store: Store?) -> Sampler {
    Sampler(SystemParts(isLookingAgain: true), store: store)
  }

  init(_ parts: SystemParts, store: Store?) {
    self.init(
      source: parts.source, observer: parts.observer, machine: parts.machine,
      launchItems: parts.launchItems, sockets: parts.sockets, stillness: parts.stillness,
      signatures: parts.signatures, machineRights: parts.machineRights, store: store)
  }

  /// - Parameter settings: What a person chose. The thresholds for Stale go to the store, so that
  ///   the command line tool finds the same as the app.
  public func update(_ settings: Settings) {
    self.settings = settings
    try? store?.save(settings.thresholds)
  }

  /// Takes one look.
  public func tick(_ detail: SampleDetail = []) -> Sample {
    let refreshing = ticks % refreshOthersEvery == 0
    ticks += 1

    let snapshot = source.snapshot(refreshingOtherUsers: refreshing)
    let detail = detail.union(oddityDetail(at: snapshot.awake))
    let now = snapshot.takenAt
    // Right after the processes, so that everything is about the same moment.
    let load = measureMachine()
    var facts = builder.facts(for: snapshot, detail: detail, watching: cleanup.watching)
    index.follow(memory)
    let observation = observer.observe(
      snapshot, remembering: memory, index: index, catalog: builder.catalog)
    let usage = meter.measure(snapshot, ownUser: ownUser) ?? Usage([:])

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
        try? store?.joinMinutes(before: now.addingTimeInterval(-Self.minuteRetention))
        try? store?.prune(before: limit)
        try? store?.pruneCleanup(before: limit, running: Set(snapshot.processes.map(\.key)))
        memory.forget(sessionsEndedBefore: limit)
        forgetItems()
      }
    }

    pendingPorts?.record(snapshot, sockets: facts.sockets, user: ownUser)
    if errands[.foreignPorts] == nil, let pendingPorts {
      if let answer = foreign {
        var current: [Int32: [UInt16: PreviousListener]] = [:]
        foreign = answer.map { listener in
          let previous = previousOpeners[listener.pid]?[listener.port]
          let resolved = pendingPorts.resolve(
            listener, in: observation.tree, user: ownUser, previous: previous, delayed: true)
          // A second holder can hide the row without settling who opened the socket.
          current[listener.pid, default: [:]][listener.port] = PreviousListener(
            answer: resolved, identityAtReading: listener.opener,
            process: observation.tree.process(listener.pid)?.key)
          return resolved
        }
        previousOpeners = current
      }
      self.pendingPorts = nil
    }
    // A later look can disprove a holder or find a new one even in another section.
    // Neither proves that an earlier socket has closed.
    if var answer = foreign, !answer.isEmpty {
      let ports = Dictionary(
        (facts.sockets?.listeners ?? []).map { ($0.port, $0.reach) }, uniquingKeysWith: max)
      for i in answer.indices where !answer[i].isLastSeen {
        switch answer[i].opener {
        case .found(let key) where observation.tree.process(key.pid)?.key != key:
          answer[i].opener = .missing
          answer[i].isLastSeen = true
        case .missing:
          if let reach = ports[answer[i].port], reach >= answer[i].reach {
            answer[i].isLastSeen = true
          }
        default: break
        }
      }
      foreign = answer
    }
    foreignIsWanted = detail.contains(.foreignPorts)
    if foreignIsWanted {
      facts.foreign = foreign
      if foreign == nil { facts.lastSeenListeners = lastSeen }
      facts.isReadingForeign = !foreignIsAnswered
    } else {
      // Outdated by the time somebody looks at them again. So they are read at once then, and the
      // last answer holds only until the new one is there.
      foreignIsAnswered = false
      foreignIsDue = Recurrence(every: .seconds(30))
    }
    facts.launch = launch
    facts.oddities = findOddities(in: observation, index: index)
    let kept = whatIsKept(at: observation)
    facts.kept = kept ?? []
    let slowdowns = followSlowdowns(in: observation)
    facts.slowed = slowdowns.slowed
    let look = Look(
      observation: observation, memory: memory, usage: usage, thresholds: settings.thresholds)
    var (sample, needsYoungerLaunchState) = builder.sample(
      from: look, facts: facts, load: load, detail: detail)
    sample.hasReadKept = kept != nil
    saveGrowth(in: sample)
    sample.fullSpeed = slowdowns.fullSpeed
    needsYoungerLaunchState = needsYoungerLaunchState || slowdowns.needsYoungerLaunchState
    keepHistory(of: sample, programs: builder.programs)
    let wanted = detail.union(judgeCleanup(at: &sample, kept: kept))
    findOut(for: sample, detail: wanted, needsYoungerLaunchState: needsYoungerLaunchState)
    return sample
  }

  /// Remembers which processes of the user worked. The time in which the app did not run is
  /// judged at the first look, before anything is watched anew.
  private func followActivity(in snapshot: Snapshot, usage: Usage) {
    if last == nil {
      needsActivityReset = memory.catchUp(with: snapshot)
    }
    memory.watch(snapshot, after: last?.takenAt, ownUser: ownUser)
    if let last, let window = activityWatch.add(usage, from: last, to: snapshot) {
      memory.absorb(window, in: snapshot, ownUser: ownUser)
    }
  }

  /// A group names only its largest increase. `aam why` can ask about any of them before
  /// the next regular save, even while no window is open.
  private func saveGrowth(in sample: Sample) {
    guard let store else { return }
    var growing: [ProcessRecord.Key: Memory.Activity] = [:]
    for group in sample.groups where group.growth != nil {
      for key in group.processes {
        guard let process = sample.observation.tree.process(key.pid), process.key == key,
          memory.growth(of: process) != nil
        else { continue }
        growing[key] = memory.activity[key]
      }
    }
    guard !growing.isEmpty else { return }
    if needsActivityReset {
      if (try? store.restartActivity(of: growing, from: memory, now: sample.takenAt)) != nil {
        needsActivityReset = false
      }
    } else {
      try? store.saveSettledMemory(of: growing)
    }
  }

  /// Measures what the whole Mac did since its figures were read the last time.
  private func measureMachine() -> MachineLoad? {
    guard let counters = machine?.counters() else { return nil }
    defer { lastCounters = counters }
    return lastCounters.flatMap { MachineLoad(previous: $0, current: counters) }
  }

  // MARK: Beside the looks

  /// Starts to find out what the looks after this one should know.
  private func findOut(for sample: Sample, detail: SampleDetail, needsYoungerLaunchState: Bool) {
    let snapshot = sample.observation.snapshot
    let isDue = launchIsDue.now(
      at: snapshot.awake, every: detail.contains(.launchItems) ? .seconds(30) : nil)
    if isDue || needsYoungerLaunchState {
      start(.launchItems) { await $0.readLaunchItems() }
    }
    if detail.contains(.foreignPorts), foreignIsDue.now(at: snapshot.awake),
      errands[.foreignPorts] == nil
    {
      let sockets = sample.facts.sockets
      let own = sockets == nil ? Set(snapshot.pids(of: ownUser)) : []
      pendingPorts = PendingPorts(snapshot, sockets: sockets, user: ownUser)
      start(.foreignPorts) { await $0.readForeignPorts(besides: own) }
    }
    // Those of background items come first, because there is hardly ever any.
    let unread = (oddities.unread + builder.unread).prefix(Self.filesPerLook)
    if !unread.isEmpty { start(.signatures) { await $0.readSignatures(of: unread) } }
  }

  /// Asks launchd what it runs. When it gives no answer the last one stays. Without it, whatever
  /// launchd runs would look like something that was left behind.
  func readLaunchItems() async {
    guard let launchItems, let answer = await Self.aside({ launchItems.state() }) else { return }
    launch = answer
    follow(answer)
  }

  private func readForeignPorts(besides own: Set<Int32>) async {
    // Whoever has asked may not look any more by the time the answer is there.
    defer { foreignIsAnswered = foreignIsWanted }
    guard let sockets else { return }
    let answer = await Self.aside { sockets.foreignListeners(besides: own) }
    if answer != nil {
      lastSeen = []
    } else if let foreign {
      lastSeen = foreign.filter(\.isLastSeen)
    }
    foreign = answer
  }

  /// Whoever knows the signatures remembers them for the next look.
  private func readSignatures(of paths: ArraySlice<String>) async {
    guard let signatures else { return }
    await Self.aside { for path in paths { _ = signatures.read(path) } }
  }

  /// Who signed the program of a process somebody asks about. Its file is read at once, while those of
  /// all others are read a few after each look.
  ///
  /// - Returns: Nil when nobody knows where its program lies. By the name alone another file would be
  ///   read.
  nonisolated public func signature(of process: ProcessRecord) async -> CodeSignature? {
    guard let signatures, process.executablePath.hasPrefix("/") else { return nil }
    return await Self.aside { signatures.read(process.executablePath) }
  }

  /// Starts something beside the looks, unless it still goes on from an earlier one.
  private func start(
    _ errand: Errand, _ work: @escaping @Sendable (isolated Sampler) async -> Void
  ) {
    guard errands[errand] == nil else { return }
    errands[errand] = Task(priority: .utility) {
      await work(self)
      errands[errand] = nil
    }
  }

  @concurrent
  private static func aside<Answer: Sendable>(
    _ work: @Sendable () -> Answer
  ) async -> Answer { work() }

  /// Returns when nothing goes on beside the looks any more.
  func settle() async {
    while let errand = errands.values.first { await errand.value }
  }

  /// Writes what is remembered to the store now, as before the app quits.
  public func flush() {
    saveMemory()
    saveHistory(ofSessions: true, includingRunningMinute: true)
  }

  private func saveMemory() {
    guard let last else { return }
    if let store, (try? store.save(memory, now: last.takenAt)) != nil {
      needsActivityReset = false
    }
  }
}

/// Tells when it is time again for something that is done now and then. Looks are 3 or 10 seconds
/// apart, so the time the Mac was awake decides, and not how many there were.
struct Recurrence {
  private let interval: Duration
  private var last: Duration?

  init(every interval: Duration) {
    self.interval = interval
  }

  /// True the first time, and then whenever the interval has passed since it last was.
  ///
  /// - Parameter shorter: The interval that counts this time instead.
  mutating func now(at awake: Duration, every shorter: Duration? = nil) -> Bool {
    if let last, awake - last < shorter ?? interval { return false }
    last = awake
    return true
  }
}
