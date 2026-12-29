import AAMCore
import Foundation

/// A made-up Mac as one look finds it.
///
/// Unless a test says otherwise nothing has worked for 3h 2m, everybody has been watched all the
/// time, nobody is connected with anybody, nothing keeps the Mac awake, no program may run virtual
/// machines, and launchd has said that it runs nothing in the background.
struct VerdictScene: Sendable {
  static let now = epoch.addingTimeInterval(500 * 3600)

  static func ago(hours: Double = 0, minutes: Double = 0) -> Date {
    now.addingTimeInterval(-(hours * 3600 + minutes * 60))
  }

  var processes: [ProcessRecord] = []
  var sessions: [Session] = []
  var engines: [Engine] = []
  var memory = Memory.empty
  /// What the processes in here did, where it is not what all others did.
  var idle: [Int32: IdleTime] = [:]
  var parents: [Int32: Int32] = [:]
  var unknownMarkers: [String: Set<String>] = [:]
  var inducedLoad: [InducedLoad] = []
  var launch: LaunchState? = LaunchState(readAt: now)
  var sockets: SocketTable? = SocketTable()
  var foreign: [ForeignListener]?
  var signatures: [String: CodeSignature] = [:]
  var keepAwake: Set<Int32>? = []
  var mayRunMachines: Set<Int32>? = []
  var slowed: Set<ProcessRecord.Key> = []
  var oddities: [Oddity] = []
  var kept: [Kept] = []
  /// Of these processes the app is one, or runs in it.
  var protected: Set<Int32> = []
  var projects: any ProjectResolver = DirectoryAsProject()
  var usage = Usage([:])
  var requests: [CleanupRequest] = []

  /// The same Mac with something changed.
  func with(_ change: (inout VerdictScene) -> Void) -> VerdictScene {
    var scene = self
    change(&scene)
    return scene
  }

  // MARK: What a look makes of it

  var knownMemory: Memory {
    var memory = memory
    for process in processes where process.userID == 501 {
      switch idle[process.pid] ?? .idle(since: Self.ago(hours: 3, minutes: 2), exactly: true) {
      case .notWatched: break
      case .busy(let since):
        memory.activity[process.key] = Memory.Activity(
          lastBusyAt: Self.now, isExact: true, busySince: since)
      case .idle(let since, let exactly):
        memory.activity[process.key] = Memory.Activity(lastBusyAt: since, isExact: exactly)
      }
    }
    return memory
  }

  var reading: Reading {
    .of(
      processes, at: Self.now, sessions: sessions, engines: engines, memory: memory,
      parents: parents, unknownMarkers: unknownMarkers)
  }

  var findings: [StaleFinding] {
    StalenessRules(ownUser: 501).findings(
      in: reading, memory: knownMemory, launch: launch, now: Self.now)
  }

  var profiler: ProcessProfiler { profiler() }

  /// - Parameter given: What is Stale, instead of what the rules find.
  func profiler(
    of given: [StaleFinding]? = nil, remembering places: ProjectPlaces = ProjectPlaces()
  ) -> ProcessProfiler {
    ProcessProfiler(
      reading: reading, usage: usage, memory: knownMemory, findings: given ?? findings,
      facts: facts, planner: planner, now: Self.now, projects: projects, places: places)
  }

  var facts: MachineFacts {
    MachineFacts(
      inducedLoad: inducedLoad, sockets: sockets, foreign: foreign, launch: launch,
      signatures: signatures, keepAwake: keepAwake, mayRunMachines: mayRunMachines,
      slowed: slowed, kept: kept, oddities: oddities)
  }

  var planner: CleanupPlanner { CleanupPlanner(ownUser: 501, protected: protected) }

  func profile(of pid: Int32) -> ProcessProfile? { profiler.profile(of: pid) }

  func verdict(of pid: Int32) -> Verdict? { profile(of: pid)?.verdict }

  // MARK: What ending something would come to

  /// Everything one look finds, worked out once for whoever asks more than one question.
  struct Look {
    let reading: Reading
    let findings: [StaleFinding]
    let groups: [LoadGroup]
    let proposer: CleanupProposer
  }

  var look: Look { look() }

  /// - Parameter given: What is Stale, instead of what the rules find.
  func look(finding given: [StaleFinding]? = nil) -> Look {
    let reading = reading
    let memory = knownMemory
    let findings =
      given
      ?? StalenessRules(ownUser: 501).findings(
        in: reading, memory: memory, launch: launch, now: Self.now)
    let groups = CulpritRanker().groups(
      in: reading.inventory, usage: usage, inducedLoad: inducedLoad, memory: memory)
    // Quicker for whoever asks more than one question.
    var catalog = ProgramCatalog.standard
    catalog.learn(processes)
    return Look(
      reading: reading, findings: findings, groups: groups,
      proposer: CleanupProposer(
        reading: reading, planner: planner, memory: memory, findings: findings, groups: groups,
        requests: requests, facts: facts, catalog: catalog))
  }

  func proposal(
    for subject: CleanupSubject, of given: [StaleFinding]? = nil
  ) -> CleanupProposal? {
    look(finding: given).proposer.proposal(for: subject)
  }

  /// What is proposed for one process with what it has started, or for that process alone.
  func proposal(ending pid: Int32, alone: Bool = false) -> CleanupProposal? {
    reading.tree.process(pid).flatMap {
      proposal(for: .process($0.key, withWhatItStarted: !alone))
    }
  }

  /// The id of the Session with this value.
  func id(_ value: String) -> SessionID {
    sessions.first { $0.id.value == value }!.id
  }
}

extension CleanupProposal {
  /// Whoever gets a signal, by identifier.
  var signalled: [Int32] { targets.map(\.process.pid) }
  var keys: [String] { cautions.map(\.key) }

  /// What the caution with this key says.
  func text(_ key: String) -> String? { cautions.first { $0.key == key }?.text }
}

extension CleanupConfirmation {
  /// What is carried out. Nil when nothing is.
  var confirmed: CleanupProposal? {
    if case .goesAhead(let proposal) = self { proposal } else { nil }
  }
  /// What a person is asked instead. Nil when they are not.
  var askedAgain: CleanupProposal? {
    if case .asksAgain(let proposal) = self { proposal } else { nil }
  }
}

// MARK: Who is on it

extension VerdictScene {
  static let storefront = "/work/storefront"
  static let gone = SessionID(harness: .claudeCode, value: "gone")
  static let markerOfGone = ["ID": "gone"]

  /// A terminal application, a shell in it, and in the shell the window of a Session.
  static let terminal = ProcessRecord.make(
    80, path: "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal")
  static let shell = ProcessRecord.make(90, parent: 80, path: "/bin/zsh", terminal: true)
  static let window = ProcessRecord.make(
    100, parent: 90, path: "/opt/bin/claude", cwd: storefront, terminal: true)
  /// Not a part of anything else here. Whoever is connected to something, it is this one.
  static let browser = ProcessRecord.make(
    70, path: "/Applications/Example Browser.app/Contents/MacOS/Example Browser")

  /// A Session called Checkout redesign, last active so many hours ago, and what else runs.
  static func session(
    _ state: SessionState, active hours: Double = 0, _ more: ProcessRecord...
  ) -> VerdictScene {
    VerdictScene(
      processes: [terminal, shell, window] + more,
      sessions: [
        .make(
          "a", root: window, project: storefront, title: "Checkout redesign", state: state,
          lastActivity: ago(hours: hours), resume: "claude --resume a", markers: ["ID": ["a"]])
      ])
  }

  /// What a Session left behind that ended 5h 2m ago. Every process has its marker.
  static func leftBehind(_ processes: ProcessRecord...) -> VerdictScene {
    VerdictScene(processes: processes).with {
      $0.remember(gone.value, title: "Import job", endedAt: ago(hours: 5, minutes: 2))
    }
  }

  /// A Session that has ended, with its name as its marker.
  mutating func remember(_ session: String, title: String? = nil, endedAt end: Date) {
    memory.sessions[SessionID(harness: .claudeCode, value: session)] = Memory.PastSession(
      project: Project(root: Self.storefront), title: title, markers: ["ID": [session]],
      lastSeenAt: end, endedAt: end)
  }

  /// Something launchd runs under a label.
  static func item(
    _ label: String = "com.example.sync", pid: Int32 = 200,
    restart: LaunchItem.Restart = .always, every seconds: Int? = nil, hasSchedule: Bool = false,
    isApple: Bool = false
  ) -> LaunchState {
    LaunchState(
      readAt: now,
      person: .init(
        labelByPID: [pid: label],
        items: [
          label: LaunchItem(
            label: label, file: "/Users/me/Library/LaunchAgents/\(label).plist",
            program: "/opt/bin/example", restart: restart, everySeconds: seconds,
            hasSchedule: hasSchedule, isApple: isApple)
        ]))
  }
}

extension SocketTable {
  /// Somebody on this Mac connected to a port of somebody else, for each of these pairs.
  static func connecting(
    _ pairs: [(client: Int32, server: Int32)], unreadable: Set<Int32> = []
  ) -> SocketTable {
    let ports = pairs.indices.map { UInt16(3000 + $0) }
    let own = pairs.indices.map { UInt16(50_000 + $0) }
    return SocketTable(
      listeners: pairs.indices.map {
        Listener(pid: pairs[$0].server, port: ports[$0], reach: .thisMac)
      },
      connections: pairs.indices.flatMap {
        [
          Connection(
            pid: pairs[$0].client, localPort: own[$0], remotePort: ports[$0], peerIsThisMac: true),
          Connection(
            pid: pairs[$0].server, localPort: ports[$0], remotePort: own[$0], peerIsThisMac: true),
        ]
      }, unreadable: unreadable)
  }

  /// Pipes, each from whoever writes into it to whoever reads from it.
  ///
  /// - Parameter readers: Those who read there what they take for their input.
  static func piping(
    _ pairs: [(from: Int32, to: Int32)], asInputOf readers: Set<Int32> = []
  ) -> SocketTable {
    SocketTable(
      pipes: pairs.enumerated().flatMap { place, pair in
        let (reading, writing) = (UInt64(2 * place + 1), UInt64(2 * place + 2))
        return [
          PipeEnd(pid: pair.from, pipe: writing, peer: reading, isWriting: true),
          PipeEnd(
            pid: pair.to, pipe: reading, peer: writing, isWriting: false,
            isInput: readers.contains(pair.to)),
        ]
      })
  }

  /// A connection to somewhere else that the process opened itself.
  static func callingOut(_ pid: Int32) -> SocketTable {
    SocketTable(connections: [
      Connection(pid: pid, localPort: 50_000, remotePort: 443, peerIsThisMac: false)
    ])
  }
}
