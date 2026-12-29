import AAMCore
import Foundation

// The shapes `aam --json` prints. Command lines and environment values are never part of them.
//
// `memoryBytes` is what processes hold. `residentBytes` was there first and keeps its meaning for
// whoever reads it: it counts shared pages and those that could be given back, and leaves out
// what the system has compressed.

struct SessionRow: Encodable {
  let id: String
  let harness: String
  let project: String
  let projectRoot: String
  let workingDirectory: String
  let title: String?
  let state: String
  let lastActivityAt: Date?
  /// Left out for a Session without a window. Its root is that of an engine, and whoever asked to
  /// end that would ask to end every Session in there.
  let rootPID: Int32?
  /// The root of the engine the Session runs in, when it runs in one.
  let enginePID: Int32?
  let processCount: Int
  let memoryBytes: UInt64
  let residentBytes: UInt64
  let resumeCommand: String?
  /// The application the Session's terminal runs in, when that can be told. Where in it is
  /// left out: a panel's title can be anything.
  let host: String?

  init(_ group: SessionInventory, host: String? = nil) {
    let session = group.session
    self.host = host
    id = session.id.description
    harness = session.id.harness.rawValue
    project = session.project.name
    projectRoot = session.project.root
    workingDirectory = session.workingDirectory
    title = session.title
    state = session.state.rawValue
    lastActivityAt = session.lastActivityAt
    rootPID = session.ownsRoot ? session.root.pid : nil
    enginePID = session.engines.first?.pid
    processCount = group.processes.count
    memoryBytes = group.memoryBytes
    residentBytes = group.processes.reduce(0) { $0 + $1.process.residentBytes }
    resumeCommand = session.resumeCommand
  }
}

struct ProcessRow: Encodable {
  let pid: Int32
  let parentPID: Int32
  /// That of its file, which often says no more than what runs it: `node`.
  let name: String
  /// What a person calls it: `vite`, `OpenCode · server`.
  let program: String
  let executablePath: String
  let evidence: String?
  /// Left out when nobody can tell, as with a process of another user while `ps` gives no answer.
  let memoryBytes: UInt64?
  /// Zero then, as it always was.
  let residentBytes: UInt64
  let isZombie: Bool
  let startedAt: Date
  /// Whether it outlived its Session. Only for what belongs to a Project and to none of its
  /// Sessions, like the next one.
  private(set) var isOrphan: Bool?
  /// Whether it belongs to a Session and nobody can tell to which.
  private(set) var isOwnerUnknown: Bool?

  /// - Parameter catalog: Has learned about the process, so that it is called what the app calls it.
  init(_ process: ProcessRecord, evidence: Evidence?, catalog: ProgramCatalog) {
    pid = process.pid
    parentPID = process.parentPID
    name = process.name
    program = catalog.program(of: process).label
    executablePath = process.executablePath
    self.evidence = evidence?.rawValue
    memoryBytes = process.isMeasured ? process.memoryBytes : nil
    residentBytes = process.residentBytes
    isZombie = process.isZombie
    startedAt = process.startedAt
  }

  init(loose attributed: AttributedProcess, catalog: ProgramCatalog) {
    self.init(attributed.process, evidence: attributed.evidence, catalog: catalog)
    isOrphan = attributed.isOrphan
    isOwnerUnknown = attributed.isOwnerUnknown
  }
}

struct SessionsReport: Encodable {
  let takenAt: Date
  let sessions: [SessionRow]

  init(_ observation: Reading) {
    takenAt = observation.snapshot.takenAt
    sessions = observation.inventory.projects.flatMap(\.sessions).map {
      SessionRow($0, host: observation.places[$0.id]?.host)
    }
  }
}

struct SessionDetail: Encodable {
  let session: SessionRow
  let processes: [ProcessRow]

  init(_ group: SessionInventory, catalog: ProgramCatalog) {
    session = SessionRow(group)
    processes = group.processes.map {
      ProcessRow($0.process, evidence: $0.evidence, catalog: catalog)
    }
  }
}

struct ProjectRow: Encodable {
  let name: String
  let root: String
  let sessions: [SessionDetail]
  /// What belongs to the Project and to none of these Sessions, such as what one of them left
  /// behind.
  let loose: [ProcessRow]
}

/// An engine and what it runs, without what it runs for a Session that is known.
struct EngineRow: Encodable {
  let harness: String
  let rootPID: Int32
  let processes: [ProcessRow]
  /// What a person reads instead of the two above, so the JSON leaves it out.
  let title: String

  private enum CodingKeys: CodingKey {
    case harness, rootPID, processes
  }

  init(_ group: EngineInventory, catalog: ProgramCatalog) {
    harness = group.engine.harness.rawValue
    rootPID = group.engine.root.pid
    processes = group.processes.map {
      ProcessRow($0.process, evidence: $0.evidence, catalog: catalog)
    }
    title = group.engine.title
  }
}

struct ProcessesReport: Encodable {
  let takenAt: Date
  let projects: [ProjectRow]
  let engines: [EngineRow]
  let unattributedCount: Int
  let unattributed: [ProcessRow]?

  init(_ observation: Reading, includeUnattributed: Bool) {
    let catalog = ProgramCatalog.learned(observation.snapshot.processes)
    takenAt = observation.snapshot.takenAt
    projects = observation.inventory.projects.map { project in
      ProjectRow(
        name: project.project.name,
        root: project.project.root,
        sessions: project.sessions.map { SessionDetail($0, catalog: catalog) },
        loose: project.loose.map { ProcessRow(loose: $0, catalog: catalog) })
    }
    engines = observation.engines.map { EngineRow($0, catalog: catalog) }
    unattributedCount = observation.inventory.unattributed.count
    unattributed =
      includeUnattributed
      ? observation.inventory.unattributed.map {
        ProcessRow($0, evidence: nil, catalog: catalog)
      } : nil
  }
}

struct CulpritRow: Encodable {
  struct Owner: Encodable {
    let kind: String
    let session: String?
    let project: String?
  }

  let title: String
  let owner: Owner
  let cpuPercent: Double
  let memoryBytes: UInt64
  let residentBytes: UInt64
  let pids: [Int32]

  init(_ culprit: LoadGroup, in snapshot: Snapshot) {
    title = culprit.title
    let project = culprit.project?.root
    owner =
      if case .session(let id) = culprit.kind {
        Owner(kind: "session", session: id.description, project: project)
      } else {
        Owner(kind: project == nil ? "none" : "project", session: nil, project: project)
      }
    cpuPercent = (culprit.cpuPercent * 10).rounded() / 10
    memoryBytes = culprit.memoryBytes
    residentBytes = snapshot.residentBytes(of: culprit.processes)
    pids = culprit.processes.map(\.pid)
  }
}

struct CulpritsReport: Encodable {
  let takenAt: Date
  let intervalSeconds: Double
  let culprits: [CulpritRow]

  init(_ observation: Reading, intervalSeconds: Double, culprits: [LoadGroup]) {
    takenAt = observation.snapshot.takenAt
    self.intervalSeconds = intervalSeconds
    self.culprits = culprits.map { CulpritRow($0, in: observation.snapshot) }
  }
}

struct MineReport: Encodable {
  let takenAt: Date
  let session: SessionRow
  let processes: [ProcessRow]

  init(takenAt: Date, group: SessionInventory, catalog: ProgramCatalog = .standard) {
    self.takenAt = takenAt
    session = SessionRow(group)
    processes = group.processes.map {
      ProcessRow($0.process, evidence: $0.evidence, catalog: catalog)
    }
  }
}

struct FindingRow: Encodable {
  struct Reason: Encodable {
    let kind: String
    let since: Date?
    let session: String?
    let pid: Int32?
  }

  let kind: String
  let reason: Reason
  let title: String
  /// Empty, like the next one, when it belongs to no Project.
  let project: String
  let projectRoot: String
  let session: String?
  let pids: [Int32]
  let memoryBytes: UInt64
  let residentBytes: UInt64
  let canCleanUp: Bool
  /// The kind and the reason in words, as the app shows them.
  let kindLabel: String
  let reasonText: String

  init(_ finding: StaleFinding, in snapshot: Snapshot) {
    let now = snapshot.takenAt
    kindLabel = finding.kind.label
    reasonText = finding.reason.text(now: now)
    kind = finding.kind.rawValue
    reason =
      switch finding.reason {
      case .sessionIdle(let since):
        Reason(kind: "sessionIdle", since: since, session: nil, pid: nil)
      case .orphan(let former, let since):
        Reason(kind: "orphan", since: since, session: former?.description, pid: nil)
      case .zombie(let parent):
        Reason(kind: "zombie", since: nil, session: nil, pid: parent)
      case .olderDuplicate(let newest):
        Reason(kind: "olderDuplicate", since: nil, session: nil, pid: newest)
      case .projectQuiet(let since):
        Reason(kind: "projectQuiet", since: since, session: nil, pid: nil)
      case .serverIdle(let since):
        Reason(kind: "serverIdle", since: since, session: nil, pid: nil)
      case .helperIdle(let since, _):
        Reason(kind: "helperIdle", since: since, session: nil, pid: nil)
      }
    title = finding.title
    project = finding.project?.name ?? ""
    projectRoot = finding.project?.root ?? ""
    session = finding.session?.description
    pids = finding.processes.map(\.pid)
    memoryBytes = finding.memoryBytes
    residentBytes = snapshot.residentBytes(of: finding.processes)
    canCleanUp = finding.canCleanUp
  }
}

struct StaleReport: Encodable {
  let takenAt: Date
  /// The memory of everything that can be cleaned up.
  let reclaimableBytes: UInt64
  /// Whether the app has watched at least one process that runs now, which judging dev servers
  /// and helpers needs.
  let activityObserved: Bool
  let findings: [FindingRow]

  init(_ observation: Reading, findings: [StaleFinding], memory: Memory) {
    takenAt = observation.snapshot.takenAt
    reclaimableBytes = findings.filter(\.canCleanUp).reduce(0) { $0 + $1.memoryBytes }
    activityObserved = observation.snapshot.processes.contains { memory.activity[$0.key] != nil }
    self.findings = findings.map { FindingRow($0, in: observation.snapshot) }
  }
}

struct RequestRow: Encodable {
  struct Refused: Encodable {
    let pid: Int32
    let reason: String
  }

  let id: String
  let createdAt: Date
  let requester: String?
  /// The Harness in whose engine it was filed, where nobody can tell the Session.
  let engine: String?
  let reason: String
  let pids: [Int32]
  let status: String
  let decidedAt: Date?
  let outcome: CleanupRequest.Outcome?
  /// Processes that were asked for and left out, when the request was filed just now.
  let refused: [Refused]

  init(_ request: CleanupRequest, refused: [CleanupPlan.Refusal]) {
    id = request.id
    createdAt = request.createdAt
    requester = request.requester?.description
    engine = request.engine?.rawValue
    reason = request.reason
    pids = request.targets.map(\.pid)
    status = request.status.rawValue
    decidedAt = request.decidedAt
    outcome = request.outcome
    self.refused = refused.map { Refused(pid: $0.process.pid, reason: $0.reason.rawValue) }
  }
}

struct RequestsReport: Encodable {
  let requests: [RequestRow]
}

extension Snapshot {
  /// The resident memory of some of the processes together. Only the JSON still tells it, so it is
  /// added up here and not everywhere processes are grouped.
  fileprivate func residentBytes(of keys: [ProcessRecord.Key]) -> UInt64 {
    let keys = Set(keys)
    return processes.reduce(0) { keys.contains($1.key) ? $0 + $1.residentBytes : $0 }
  }
}

func printJSON(_ value: some Encodable) throws {
  print(try jsonText(value, .prettyPrinted))
}

/// Every key in a fixed order, and nothing in it that would control a terminal.
func jsonText(
  _ value: some Encodable, _ layout: JSONEncoder.OutputFormatting = []
) throws -> String {
  let encoder = JSONEncoder()
  encoder.dateEncodingStrategy = .iso8601
  encoder.outputFormatting = layout.union([.sortedKeys, .withoutEscapingSlashes])
  return ShellText.escapedJSON(String(decoding: try encoder.encode(value), as: UTF8.self))
}
