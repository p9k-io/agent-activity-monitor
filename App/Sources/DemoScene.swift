#if DEBUG
  import AAMCore
  import AAMPlatform
  import Foundation

  /// What there is on the made-up Mac when the demo begins, and what the app has seen and done there
  /// by then. `DemoData` has the content.
  ///
  /// It is put together from parts, each with everything that belongs to it. Nobody writes down a
  /// finding, a Verdict or an Oddity: the rules of the app have to find them.
  nonisolated struct DemoScene: Sendable {
    var processes: [DemoProcess] = []
    var sessions: [DemoSession] = []
    var engines: [DemoEngine] = []
    /// Markers of which no Harness can tell whose they are.
    var unknownMarkers: [String: Set<String>] = [:]
    var loads: [DemoLoad] = []
    var network = DemoNetwork()
    var items: [DemoItem] = []
    /// Programs that somebody else has signed than their place tells.
    var signers: [String: (signer: CodeSigner, identifier: String?)] = [:]
    var memory = DemoMemory()
    var heat = ProcessInfo.ThermalState.fair
    /// Whether macOS shows what the app has to say.
    var canNotify = true
    /// Why the store cannot be opened.
    var storeProblem: String?
    /// The processes a person has slowed down, each with what it had started.
    var slowed: [Int32] = []
    /// What a backup reads, in megabytes a second. macOS does not tell whose that is.
    var backup = 0.0
    /// What happens when somebody says so, one after the other.
    var steps: [DemoStep] = []
    /// How long the Sampler has looked when the demo begins, in seconds. How the load went, and what
    /// lasts, it can tell only from what it has seen.
    var leadIn = 600.0
    /// What the app remembers.
    var past = DemoPast()
    /// What there has been too little of, as History has it. The looks find it by themselves.
    var overload: DemoOverload?
    /// Whether History knows anything.
    var isRecorded = true

    /// Adds another part.
    mutating func add(_ part: DemoScene) {
      processes += part.processes
      sessions += part.sessions
      engines += part.engines
      unknownMarkers.merge(part.unknownMarkers) { $0.union($1) }
      loads += part.loads
      network.add(part.network)
      items += part.items
      signers.merge(part.signers) { first, _ in first }
      slowed += part.slowed
      steps += part.steps
      past.add(part.past)
    }

    /// A process with everything it has started.
    func family(of pid: Int32) -> Set<Int32> {
      var family: Set<Int32> = [pid]
      while true {
        let all = family.union(processes.filter { family.contains($0.parent) }.map(\.pid))
        guard all.count > family.count else { return family }
        family = all
      }
    }

    /// The identity of one of its processes.
    func key(_ pid: Int32) -> ProcessRecord.Key? {
      processes.first { $0.pid == pid }.map {
        ProcessRecord.Key(pid: pid, startedAt: DemoHistory.now + $0.start)
      }
    }
  }

  /// One made-up Session.
  nonisolated struct DemoSession: Sendable {
    let id: SessionID
    /// The process of its window. Nil for one that goes on in an engine alone.
    var window: Int32?
    let project: Project
    let title: String?
    var state: SessionState
    /// How many hours ago somebody did something in it. Nil when nobody can tell.
    var idle: Double? = 0
    /// Where in its Host the terminal is.
    var location: String?
    /// The engine its work goes on in, and what runs there for it.
    var engine: Int32?
    var branches: [Int32] = []
    var isOpenInApp = false
    /// The conversation its window may show by now.
    var mayShow: OtherConversation?
    /// What marks a process as one of this Session.
    var markers: [String: Set<String>] = [:]
    /// False when nobody can tell which conversation it is.
    var isKnown = true
  }

  /// The server of a Harness that works for many Sessions.
  nonisolated struct DemoEngine: Sendable {
    let root: Int32
    /// Whether the Harness starts it again.
    let comesBack: Bool
  }

  /// Load that something else than its parent has caused.
  nonisolated struct DemoLoad: Sendable {
    let id: String
    let kind: InducedLoad.Kind
    let title: String
    let program: Program
    let processes: [Int32]
    var holder: Int32?
    var stopCommand: String?
  }

  /// What is known about the memory of the whole Mac besides what each process holds.
  nonisolated struct DemoMemory: Sendable {
    static let gigabyte = 1_073_741_824.0

    /// What macOS itself holds.
    var system = 2.7 * gigabyte
    /// What is not taken up although somebody holds it, because it is compressed or on the disk.
    var saved = 0.3 * gigabyte
    var swap = 0.4 * gigabyte
    /// What programs have freed and macOS has not taken back yet.
    var freed = 1.9 * gigabyte
    var pressure = MemoryPressure.normal
    /// Since when, in seconds from the moment the demo is about.
    var pressureSince = -245.0
  }

  /// Something that happens while the demo runs.
  nonisolated struct DemoStep: Sendable {
    enum Event: Sendable {
      case start(DemoProcess)
      case end(Int32)
      case connect(DemoNetwork.Client)
      case session(SessionID, SessionState)
      case work(Int32, DemoProcess.Work)
      /// It works for so many seconds and rests again.
      case workFor(Double, Int32, DemoProcess.Work)
      /// The Mac sleeps for so many seconds and wakes up.
      case sleep(Double)
      /// macOS stops telling who keeps the Mac awake.
      case hideWhoKeepsAwake
    }

    /// What has happened, as it is told in the terminal.
    let text: String
    let events: [Event]

    init(_ text: String, _ events: Event...) {
      self.init(text, events)
    }

    init(_ text: String, _ events: [Event]) {
      self.text = text
      self.events = events
    }
  }

  /// What the app has seen and done before the demo begins.
  nonisolated struct DemoPast: Sendable {
    /// What marks a process as one of a Session that has ended, by the identifier of that.
    static let marker = "DEMO_SESSION"

    /// A Session that has ended, with the processes it has left behind.
    struct Ended: Sendable {
      let session: SessionID
      let project: Project
      let title: String
      /// How many hours ago.
      let hours: Double
      let left: [Int32]
    }

    var ended: [Ended] = []
    var requests: [DemoRequest] = []
    var journal: [CleanupRecord] = []
    /// What a person has chosen to keep, with the name it had then.
    var kept: [Int32: String] = [:]

    mutating func add(_ other: DemoPast) {
      ended += other.ended
      requests += other.requests
      journal += other.journal
      kept.merge(other.kept) { first, _ in first }
    }
  }

  /// A Cleanup request about made-up processes.
  nonisolated struct DemoRequest: Sendable {
    let id: String
    /// How many minutes ago it was filed.
    let minutes: Double
    var requester: SessionID?
    /// Set for one that was filed inside an engine.
    var engine: HarnessID?
    let reason: String
    let targets: [Int32]
    var status = CleanupRequest.Status.pending
    var outcome: CleanupRequest.Outcome?
  }

  extension DemoScene {
    /// Writes down what the app knows when the demo begins, as it would have done itself.
    nonisolated func write(to store: Store) throws {
      if isRecorded {
        for offset in [600.0, 620] {
          try store.markStall(at: DemoHistory.now - offset, now: DemoHistory.now)
        }
      }
      let start = DemoHistory.now - leadIn
      var memory = Memory.empty
      for ended in past.ended {
        let at = DemoHistory.now - (ended.hours * 3600).rounded()
        memory.sessions[ended.session] = Memory.PastSession(
          project: ended.project, title: ended.title,
          markers: [DemoPast.marker: [ended.session.value]], lastSeenAt: at, endedAt: at)
        for key in ended.left.compactMap(key) {
          memory.lineage[key] = Memory.Lineage(session: ended.session, project: ended.project)
        }
      }

      let look = DemoMac(self).snapshot()
      let made = Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0) })
      for process in look.processes where process.userID == getuid() {
        guard let known = made[process.pid], known.firstSeen == nil else { continue }
        let works = known.lastWork == nil && known.work.counts
        // Whoever does nothing at all did so when it was started.
        let last =
          works ? start : min(start, DemoHistory.now + (known.lastWork ?? known.start + 20))
        // Everybody has begun to work at another moment.
        let began = max(process.startedAt, start - 240 - Double(process.pid % 41) * 130)
        memory.activity[process.key] = Memory.Activity(
          lastBusyAt: last, isExact: known.isWatched,
          busySince: !works ? nil : known.hasNoBreak ? process.startedAt : began,
          cpu: process.cpuTime + process.collectedCPUTime,
          disk: process.disk.map { $0.read + $0.written } ?? 0,
          settled: start.timeIntervalSince(process.startedAt) < 600
            ? nil
            : Memory.Settled(
              bytes: known.settledMegabytes.map { UInt64($0 * 1_048_576) } ?? process.memoryBytes,
              at: process.startedAt + 600))
      }
      memory.activityAsOf = look.takenAt
      memory.activityAwake = look.awake
      try store.save(memory, now: look.takenAt)

      for request in past.requests { try store.add(self.request(request)) }
      for record in past.journal { try store.add(record) }
      let kept = past.kept.compactMap { pid, name in
        key(pid).map { Kept(key: $0, name: name, since: DemoHistory.now - 7200) }
      }
      if !kept.isEmpty { try store.keep(kept) }
    }

    private nonisolated func request(_ made: DemoRequest) -> CleanupRequest {
      let filed = DemoHistory.now - made.minutes * 60
      return CleanupRequest(
        id: made.id, createdAt: filed, requester: made.requester, engine: made.engine,
        reason: made.reason,
        // What was cleaned up is not there any more.
        targets: made.targets.map {
          key($0) ?? ProcessRecord.Key(pid: $0, startedAt: filed - 1800)
        },
        status: made.status, decidedAt: made.status == .pending ? nil : filed + 200,
        outcome: made.outcome)
    }
  }
#endif
