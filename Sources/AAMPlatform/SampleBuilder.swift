import AAMCore
import Foundation

/// Puts a Sample together from a look, for the app and the command line tool alike.
///
/// It also knows what a Sample says about the looks before: since when something is a Culprit and
/// how the load went. Whoever looks again and again keeps one.
struct SampleBuilder {
  /// How long the load of the whole Mac is kept to show how it went.
  private static let recentSpan: TimeInterval = 600

  /// CPU use, in percent of one core, from which something counts as a Culprit.
  var culpritThreshold = Sampler.Settings().culpritThreshold

  private let observer: Observer
  private let sockets: (any SocketSource)?
  private let stillness: (any StillnessSource)?
  private let signatures: (any SignatureSource)?
  private let ownUser: UInt32
  private let waitsForSignatures: Bool

  /// Knows the programs of the latest look, so that it is quick to ask about them.
  private(set) var catalog = ProgramCatalog.standard
  private var tracker = CulpritTracker()
  private var overloads = OverloadDetector()
  private var recent: [MachineLoad] = []
  private let places = ProjectPlaces()
  /// Who signed the programs that ran at the latest look that asked for it.
  private var signed: [String: CodeSignature] = [:]
  /// The processes of that look, each with its program.
  private var signedFor: [ProcessRecord.Key: String] = [:]

  /// - Parameter waitsForSignatures: Whether the signatures of what is Stale are read when nobody
  ///   knows them yet. That can take a while, so whoever looks again soon goes without them once.
  init(
    observer: Observer, sockets: (any SocketSource)?, stillness: (any StillnessSource)?,
    signatures: (any SignatureSource)?, ownUser: UInt32, waitsForSignatures: Bool = false
  ) {
    self.observer = observer
    self.sockets = sockets
    self.stillness = stillness
    self.signatures = signatures
    self.ownUser = ownUser
    self.waitsForSignatures = waitsForSignatures
  }

  /// What can be found out about the Mac at once. It is about the same moment as the snapshot
  /// only when nothing comes between the two. What takes longer is up to whoever looks: what
  /// launchd runs, the ports of others, and signatures nobody has read yet.
  mutating func facts(for snapshot: Snapshot, detail: SampleDetail) -> MachineFacts {
    var facts = MachineFacts()
    defer { catalog.learn(snapshot.processes) }
    if detail.contains(.sockets) {
      facts.sockets = sockets?.table(of: snapshot.pids(of: ownUser))
      facts.keepAwake = stillness?.signs(of: [])?.keepAwake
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
    for process in snapshot.processes where signedFor[process.key] != process.executablePath {
      started.insert(process.executablePath)
    }
    var known: [String: CodeSignature] = [:]
    for path in snapshot.programs {
      known[path] = (started.contains(path) ? nil : signed[path]) ?? signatures.known(path)
    }
    signed = known
    signedFor = Dictionary(
      snapshot.processes.map { ($0.key, $0.executablePath) }, uniquingKeysWith: { $1 })
    return known
  }

  /// - Parameter load: What the whole Mac did since the look before.
  /// - Returns: The Sample, and whether launchd should be asked again to tell what is Stale.
  mutating func sample(
    from look: Look, facts: MachineFacts, load: MachineLoad?, detail: SampleDetail
  ) -> (sample: Sample, needsYoungerLaunchState: Bool) {
    let reading = look.observation
    let now = reading.snapshot.takenAt
    let usage = look.usage ?? Usage([:])

    let ranker = CulpritRanker(threshold: culpritThreshold)
    let groups = ranker.groups(
      in: reading.inventory, usage: usage, inducedLoad: facts.inducedLoad, memory: look.memory,
      catalog: catalog)
    remember(load, at: now)
    if let load {
      let programs = ranker.programs(
        in: reading.inventory, usage: usage, inducedLoad: facts.inducedLoad, catalog: catalog)
      overloads.update(load, programs: programs)
    }
    let stale = StalenessRules(
      ownUser: ownUser, thresholds: look.thresholds, catalog: catalog
    )
    .judge(reading, memory: look.memory, launch: facts.launch, now: now)
    var facts = facts
    var profiles: [ProcessProfile] = []
    if detail.contains(.profiles) {
      if let signatures {
        // Whether something can go depends on them, whatever else anybody wants to know.
        for path in stale.findings.programs(in: reading) where facts.signatures[path] == nil {
          facts.signatures[path] =
            waitsForSignatures ? signatures.read(path) : signatures.known(path)
        }
      }
      profiles = ProcessProfiler(
        reading: reading, usage: usage, memory: look.memory, findings: stale.findings,
        facts: facts,
        planner: CleanupPlanner(ownUser: ownUser, protectingAppIn: reading.tree), now: now,
        catalog: catalog, projects: observer.projects, places: places
      ).profiles()
    }

    let sample = Sample(
      observation: reading, usage: usage, memory: look.memory, groups: groups,
      culprits: tracker.track(ranker.culprits(among: groups), at: now), findings: stale.findings,
      facts: facts, profiles: profiles, machine: load, recent: recent, overload: overloads.current)
    return (sample, stale.needsYoungerLaunchState)
  }

  /// Adds the load since the look before, and lets go of what is not from the last ten minutes.
  /// The clock decides that, so a night asleep leaves nothing of the evening.
  private mutating func remember(_ load: MachineLoad?, at now: Date) {
    // Below zero is what a clock that was set back since has put in the future.
    recent.removeAll { !(0..<Self.recentSpan).contains(now.timeIntervalSince($0.takenAt)) }
    if let load { recent.append(load) }
  }
}

extension [StaleFinding] {
  /// The path of every program in them, once.
  func programs(in reading: Reading) -> [String] {
    var seen: Set<String> = []
    return flatMap(\.processes).compactMap { reading.tree.process($0.pid)?.executablePath }
      .filter { seen.insert($0).inserted }
  }
}

extension Snapshot {
  func pids(of user: UInt32) -> [Int32] {
    processes.filter { $0.userID == user }.map(\.pid)
  }

  /// The path of every program that runs, once, from the one that has run for longest.
  var programs: [String] {
    var seen: Set<String> = []
    return processes.map(\.executablePath).filter { seen.insert($0).inserted }
  }
}
