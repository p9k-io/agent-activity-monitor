import AAMCore
import Foundation

/// Puts a Sample together from a look, for the app and the command line tool alike.
///
/// It also knows what a Sample says about the looks before: since when something is a Culprit and
/// how the load went. Whoever looks again and again keeps one.
struct SampleBuilder {
  /// How long the load of the whole Mac is kept to show how it went.
  private static let recentSpan: TimeInterval = 600

  private let observer: Observer
  private let sockets: (any SocketSource)?
  private let stillness: (any StillnessSource)?
  private let signatures: (any SignatureSource)?
  private let machineRights: (any MachineRightsSource)?
  private let ownUser: UInt32

  /// Knows the programs of the latest look, so that it is quick to ask about them.
  private(set) var catalog = ProgramCatalog.standard
  private var tracker = CulpritTracker()
  private var overloads = OverloadDetector()
  private var recent: [MachineLoad] = []
  private var lastAwake: Duration?
  /// What every program took since the previous process snapshot.
  private(set) var programs: [ProgramShare] = []
  private let places = ProjectPlaces()
  /// Who signed the programs that ran at the latest look that asked for it.
  private var signed: [String: CodeSignature] = [:]
  /// The processes of that look, each with its program and what was known about it. Every look
  /// asks about each of them.
  private var signedFor: [ProcessRecord.Key: (program: String, signature: CodeSignature?)] = [:]
  /// The programs of that look whose files nobody had read by then.
  private(set) var unread: [String] = []
  /// What tells whether the processes a Cleanup rule watches are at rest, at the latest look.
  private(set) var stillnessSigns: StillnessSigns?

  init(
    observer: Observer, sockets: (any SocketSource)?, stillness: (any StillnessSource)?,
    signatures: (any SignatureSource)?, machineRights: (any MachineRightsSource)?, ownUser: UInt32
  ) {
    self.observer = observer
    self.sockets = sockets
    self.stillness = stillness
    self.signatures = signatures
    self.machineRights = machineRights
    self.ownUser = ownUser
  }

  /// What can be found out about the Mac at once. It is about the same moment as the snapshot
  /// only when nothing comes between the two. What takes longer is up to whoever looks: what
  /// launchd runs, the ports of others, and signatures nobody has read yet.
  ///
  /// - Parameter watched: The processes a Cleanup rule watches. It cannot tell anything about them
  ///   without the sockets, whether anybody else has asked for those or not.
  mutating func facts(
    for snapshot: Snapshot, detail: SampleDetail, watching watched: [Int32] = []
  ) -> MachineFacts {
    var facts = MachineFacts()
    defer { catalog.learn(snapshot.processes) }
    stillnessSigns = nil
    if detail.contains(.sockets) || !watched.isEmpty {
      facts.sockets = sockets?.table(of: snapshot.pids(of: ownUser))
      stillnessSigns = stillness?.signs(of: watched)
      facts.keepAwake = stillnessSigns?.keepAwake
      facts.mayRunMachines = machineRights?.holders(
        among: snapshot.processes.filter { $0.userID == ownUser })
    }
    facts.inducedLoad = observer.inducedLoad(in: snapshot)
    if detail.contains(.signatures), let signatures {
      facts.signatures = known(to: signatures, in: snapshot)
    }
    return facts
  }

  /// Who signed the programs that run, as far as their files were read.
  ///
  /// It takes a look at a file to tell whether it still is the one that was read. A process goes
  /// on with the file it was started from, so that is worth it only when nothing is known about a
  /// program yet, and when another process has started it since.
  private mutating func known(
    to signatures: any SignatureSource, in snapshot: Snapshot
  ) -> [String: CodeSignature] {
    var started: Set<String> = []
    for process in snapshot.processes
    where signedFor[process.key]?.program != process.executablePath {
      started.insert(process.executablePath)
    }
    let programs = snapshot.programs
    var known: [String: CodeSignature] = [:]
    for path in programs {
      known[path] = (started.contains(path) ? nil : signed[path]) ?? signatures.known(path)
    }
    signed = known
    unread = programs.filter { known[$0] == nil }
    signedFor = Dictionary(
      snapshot.processes.map { ($0.key, ($0.executablePath, known[$0.executablePath])) },
      uniquingKeysWith: { $1 })
    return known
  }

  /// Who signed the program of a process, as far as the latest look that asked for it knew. Nil for
  /// one that has started since: another file may lie there by now.
  func signature(of process: ProcessRecord) -> CodeSignature? {
    guard let known = signedFor[process.key], known.program == process.executablePath
    else { return nil }
    return known.signature
  }

  /// The same of any other file, as far as it was read. Nil as well when it has changed since.
  func signature(ofFile path: String) -> CodeSignature? { signatures?.known(path) }

  /// What is odd about the programs and the background items of a look.
  func oddities(
    in reading: Reading, launch: LaunchState?, index: AttributionIndex, history: OddityHistory,
    signature: (ProcessRecord) -> CodeSignature?, signatureOfFile: (String) -> CodeSignature?
  ) -> [Oddity] {
    OddityRules(catalog: catalog, projects: observer.projects).judge(
      reading, launch: launch, index: index, history: history, now: reading.snapshot.takenAt,
      signature: signature, signatureOfFile: signatureOfFile)
  }

  /// - Parameter load: What the whole Mac did since the look before.
  /// - Returns: The Sample, and whether launchd should be asked again to tell what is Stale.
  mutating func sample(
    from look: Look, facts: MachineFacts, load: MachineLoad?, detail: SampleDetail
  ) -> (sample: Sample, needsYoungerLaunchState: Bool) {
    let reading = look.observation
    var facts = facts
    if let listeners = facts.sockets?.listeners, !listeners.isEmpty {
      if detail.contains(.foreignPorts) {
        let pids = Set(listeners.map(\.pid))
        let keys = observer.listenerKeys(for: pids, user: ownUser)
        facts.unconfirmedListeners = pids.filter { pid in
          guard let process = reading.tree.process(pid), process.userID == ownUser else {
            return true
          }
          return !keys.contains(process.key)
        }
      } else {
        facts.awaitingListenerCheck = true
      }
    }
    let now = reading.snapshot.takenAt
    let usage = look.usage ?? Usage([:])

    let ranker = CulpritRanker()
    let groups = ranker.groups(
      in: reading.inventory, usage: usage, inducedLoad: facts.inducedLoad, memory: look.memory,
      catalog: catalog)
    remember(load, at: now)
    let awake = reading.snapshot.awake
    let elapsed = lastAwake.map { awake - $0 } ?? load?.awake ?? .zero
    lastAwake = awake
    programs = ranker.programs(
      in: reading.inventory, usage: usage, inducedLoad: facts.inducedLoad, catalog: catalog)
    overloads.update(load, programs: programs, elapsed: elapsed)
    let stale = StalenessRules(
      ownUser: ownUser, thresholds: look.thresholds, catalog: catalog
    )
    .judge(reading, memory: look.memory, launch: facts.launch, now: now)
    var sample = Sample(
      observation: reading, usage: usage, memory: look.memory, groups: groups,
      culprits: tracker.track(ranker.culprits(among: groups), at: now), findings: stale.findings,
      facts: facts, catalog: catalog, machine: load, recent: recent,
      overload: overloads.current(at: load?.takenAt ?? now))
    if detail.contains(.profiles) {
      let profiler = profiler(of: sample)
      sample.profiles = profiler.profiles()
      sample.canGo = profiler.canGo
    }
    return (sample, stale.needsYoungerLaunchState)
  }

  /// Knows everything there is to say about the processes of a look.
  func profiler(of sample: Sample) -> ProcessProfiler {
    ProcessProfiler(
      reading: sample.observation, usage: sample.usage, memory: sample.memory,
      findings: sample.findings, facts: sample.facts,
      planner: CleanupPlanner(ownUser: ownUser, protectingAppIn: sample.observation.tree),
      now: sample.takenAt, catalog: catalog, projects: observer.projects, places: places)
  }

  /// Adds the load since the look before, and lets go of what is not from the last ten minutes.
  /// The clock decides that, so a night asleep leaves nothing of the evening.
  private mutating func remember(_ load: MachineLoad?, at now: Date) {
    // Below zero is what a clock that was set back since has put in the future.
    recent.removeAll { !(0..<Self.recentSpan).contains(now.timeIntervalSince($0.takenAt)) }
    if let load { recent.append(load) }
  }
}

extension Snapshot {
  func pids(of user: UInt32) -> [Int32] {
    processes.filter { $0.userID == user }.map(\.pid)
  }

  /// The processes of a user that a table of sockets tells about.
  ///
  /// Whoever could not be read is left out, so that its ports are found out like those of other
  /// users. They would be missing from both answers otherwise, and pass for free ones.
  func pids(of user: UInt32, toldBy sockets: SocketTable?) -> Set<Int32> {
    Set(pids(of: user)).subtracting(sockets?.unreadable ?? [])
  }

  /// The path of every program that runs, once, from the one that has run for longest.
  var programs: [String] {
    var seen: Set<String> = []
    return processes.map(\.executablePath).filter { seen.insert($0).inserted }
  }
}
