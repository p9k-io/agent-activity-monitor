#if DEBUG
  import AAMCore
  import AAMPlatform
  import Foundation

  /// What there is on the made-up Mac when the demo begins, and what the app has seen and done there
  /// by then. `DemoData` has the content.
  nonisolated struct DemoScene: Sendable {
    var processes: [DemoProcess] = []
    var sessions: [DemoSession] = []
    var inducedLoad: [InducedLoad] = []
    var listeners: [Listener] = []
    /// The ports of other users. Nil when they cannot be told.
    var foreignListeners: [ForeignListener]? = []
    /// Whether macOS shows what the app has to say.
    var canNotify = true
    /// What the app remembers.
    var past = DemoPast()

    /// The identities of some of its processes.
    func keys(_ pids: Int32...) -> [ProcessRecord.Key] {
      pids.compactMap { pid in processes.first { $0.pid == pid }?.key }
    }
  }

  /// One made-up process.
  ///
  /// Apart from launchd each has an identifier above the highest one macOS gives out, so that none of
  /// them can name a real process.
  nonisolated struct DemoProcess: Sendable {
    let pid: Int32
    var parent: Int32 = 1
    let path: String
    var arguments: [String] = []
    var folder: String?
    /// The memory it holds.
    let megabytes: Double
    /// How many hours ago it started. The Mac itself was started in the morning, less than eleven
    /// hours ago.
    let hours: Double
    /// CPU use, in percent of one core. One that does nothing has none.
    var cpu = 0.0
    /// What it reads from the disk and writes to it, in megabytes a second.
    var reads = 0.0
    var writes = 0.0
    /// How many hours ago it worked for the last time, when it works no more.
    var idle: Double?
    var user = getuid()
    var hasTerminal = false
    var isInDock = false
    var ignoresPoliteRequest = false

    var key: ProcessRecord.Key {
      ProcessRecord.Key(pid: pid, startedAt: DemoHistory.now - hours * 3600)
    }
  }

  /// One made-up Session, for as long as its root process runs.
  nonisolated struct DemoSession: Sendable {
    let id: SessionID
    let root: Int32
    let project: Project
    let title: String
    let state: SessionState
    /// How many hours ago somebody did something in it.
    var idle = 0.0
    /// Where in its Host the terminal is.
    var location: String?
  }

  /// What the app has seen and done before the demo begins.
  nonisolated struct DemoPast: Sendable {
    /// Sessions that have ended, with the processes each has left behind.
    var ended: [(session: SessionID, past: Memory.PastSession, left: [Int32])] = []
    var requests: [CleanupRequest] = []
    var journal: [CleanupRecord] = []
    var kept: [Kept] = []
  }

  extension DemoScene {
    /// Writes down what the app knows when the demo begins, as it would have done itself.
    nonisolated func write(to store: Store) throws {
      let start = DemoHistory.now - DemoMac.leadIn
      var memory = Memory.empty
      for (id, past, left) in past.ended {
        memory.sessions[id] = past
        for key in processes.filter({ left.contains($0.pid) }).map(\.key) {
          memory.lineage[key] = Memory.Lineage(session: id, project: past.project)
        }
      }
      let mac = DemoMac(self)
      let look = mac.snapshot()
      let idle = Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0.idle) })
      for process in look.processes where process.userID == getuid() {
        let hours = idle[process.pid] ?? nil
        memory.activity[process.key] = Memory.Activity(
          lastBusyAt: hours.map { DemoHistory.now - $0 * 3600 } ?? start, isExact: true,
          busySince: hours == nil ? process.startedAt : nil,
          cpu: process.cpuTime, disk: process.disk.map { $0.read + $0.written } ?? 0,
          settled: Memory.Settled(bytes: process.memoryBytes, at: process.startedAt + 600))
      }
      memory.activityAsOf = look.takenAt
      memory.activityAwake = look.awake
      try store.save(memory, now: look.takenAt)
      for request in past.requests { try store.add(request) }
      for record in past.journal { try store.add(record) }
      if !past.kept.isEmpty { try store.keep(past.kept) }
    }
  }

  // MARK: Who sorts what runs there

  /// Finds the made-up Sessions of one Harness.
  nonisolated struct DemoHarness: HarnessAdapter {
    let harness: HarnessID
    let scene: DemoScene
    let markerNames: Set<String> = []

    func sessions(in snapshot: Snapshot) -> [Session] {
      let running = Set(snapshot.processes.map(\.key))
      return scene.sessions.compactMap { session in
        guard session.id.harness == harness, let root = scene.keys(session.root).first,
          running.contains(root)
        else { return nil }
        let command = harness == .codex ? "codex resume" : "claude --resume"
        return Session(
          id: session.id, root: root, project: session.project,
          workingDirectory: session.project.root, title: session.title, state: session.state,
          lastActivityAt: session.state == .working
            ? snapshot.takenAt : DemoHistory.now - session.idle * 3600,
          resumeCommand: "\(command) \(session.id.value)", markers: [:])
      }
    }
  }

  nonisolated struct DemoLinker: InducedLoadLinker {
    let scene: DemoScene

    func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
      let running = Set(snapshot.processes.map(\.key))
      return scene.inducedLoad.filter { $0.processes.contains(where: running.contains) }
    }
  }

  /// Knows where in the made-up terminal each Session is.
  nonisolated struct DemoHost: HostAdapter {
    let scene: DemoScene

    func refine(
      _ places: [SessionID: HostPlace], sessions: [Session]
    ) -> [SessionID: HostPlace] {
      var refined = places
      for session in scene.sessions {
        guard let place = places[session.id], let location = session.location else { continue }
        refined[session.id] = HostPlace(
          host: place.host, hostPID: place.hostPID, location: location, reference: [:])
      }
      return refined
    }

    func show(_ place: HostPlace) -> Bool { true }
  }

  /// Every folder next to each other in the made-up `work` is a Project.
  nonisolated struct DemoProjects: ProjectResolver {
    func project(for directory: String) -> Project {
      let parts = directory.split(separator: "/")
      guard parts.starts(with: ["Users", "demo", "work"]), parts.count > 3 else {
        return Project(root: directory)
      }
      return Project(root: "/" + parts.prefix(4).joined(separator: "/"))
    }
  }
#endif
