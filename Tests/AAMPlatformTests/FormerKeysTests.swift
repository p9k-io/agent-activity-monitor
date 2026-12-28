import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// Scripts and agents read what `aam` prints. Every key that version 0.1.1 had is still there, with
/// a value of the same type. New ones may come.
struct FormerKeysTests {
  static let project = Project(root: "/work/alpha")
  static let window = ProcessRecord.make(100, path: "/opt/bin/claude")
  static let stranger = ProcessRecord.make(900, path: "/usr/libexec/other")
  static let session = Session(
    id: SessionID(harness: .claudeCode, value: "a"), root: window.key, project: project,
    workingDirectory: project.root, title: "Fix the login", state: .idle, lastActivityAt: epoch,
    resumeCommand: "claude --resume a", markers: [:])
  static let group = SessionInventory(
    session: session,
    processes: [AttributedProcess(process: window, evidence: .tree, kind: .harness)])
  static let reading = Reading(
    snapshot: .of(window, stranger), sessions: [session],
    inventory: Inventory(
      takenAt: epoch,
      projects: [ProjectInventory(project: project, sessions: [group], loose: [])],
      unattributed: [stranger]),
    places: [
      session.id: HostPlace(host: "Example Terminal", hostPID: 80, location: nil, reference: [:])
    ])

  static let keysOfSession = [
    "harness string", "host string", "id string", "lastActivityAt string", "processCount number",
    "project string", "projectRoot string", "residentBytes number", "resumeCommand string",
    "rootPID number", "state string", "title string", "workingDirectory string",
  ]
  static let keysOfProcess = [
    "evidence string", "executablePath string", "isZombie bool", "name string",
    "parentPID number", "pid number", "residentBytes number", "startedAt string",
  ]

  /// Every key in a value by the way to it, with the type of what it holds.
  func keys(_ value: some Encodable) throws -> Set<String> {
    func paths(_ value: JSONValue, _ way: String) -> [String] {
      switch value {
      case .object(let members):
        members.flatMap { key, member in paths(member, way.isEmpty ? key : "\(way).\(key)") }
      case .array(let elements): elements.flatMap { paths($0, "\(way)[]") }
      case .string: ["\(way) string"]
      case .integer, .number: ["\(way) number"]
      case .bool: ["\(way) bool"]
      case .null: ["\(way) null"]
      }
    }
    let json = try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(value).utf8))
    return Set(paths(json, ""))
  }

  /// Which of the keys a value has not.
  func missing(_ expected: [String], in value: some Encodable) throws -> Set<String> {
    Set(expected).subtracting(try keys(value))
  }

  func below(_ way: String, _ keys: [String]) -> [String] { keys.map { "\(way).\($0)" } }

  @Test func `sessions, ps and mine`() throws {
    #expect(
      try missing(
        ["takenAt string"] + below("sessions[]", Self.keysOfSession),
        in: SessionsReport(Self.reading)
      ).isEmpty)
    // Only the list of Sessions tells where their terminals are.
    let session = Self.keysOfSession.filter { $0 != "host string" }
    #expect(
      try missing(
        ["takenAt string", "projects[].name string", "projects[].root string"]
          + ["unattributedCount number"]
          + below("unattributed[]", Self.keysOfProcess)
          .filter { !$0.contains("evidence") }
          + below("projects[].sessions[].session", session)
          + below("projects[].sessions[].processes[]", Self.keysOfProcess),
        in: ProcessesReport(Self.reading, includeUnattributed: true)
      ).isEmpty)
    #expect(
      try missing(
        ["takenAt string"] + below("session", session) + below("processes[]", Self.keysOfProcess),
        in: MineReport(takenAt: epoch, group: Self.group)
      ).isEmpty)
  }

  @Test func `culprits and stale`() throws {
    let culprit = LoadGroup(
      id: "a", title: "Fix the login", kind: .session(Self.session.id), project: Self.project,
      cpuPercent: 50, memoryBytes: 1, processes: [Self.window.key])
    #expect(
      try missing(
        [
          "culprits[].cpuPercent number", "culprits[].owner.kind string",
          "culprits[].owner.project string", "culprits[].owner.session string",
          "culprits[].pids[] number", "culprits[].residentBytes number",
          "culprits[].title string", "intervalSeconds number", "takenAt string",
        ], in: CulpritsReport(Self.reading, intervalSeconds: 1, culprits: [culprit])
      ).isEmpty)

    let findings = [
      StaleFinding.Reason.orphan(formerSession: Self.session.id, since: epoch), .zombie(parent: 1),
    ].map {
      StaleFinding(
        kind: .ownerlessLeftover, reason: $0, title: "other", project: Self.project,
        session: Self.session.id, processes: [Self.window.key], memoryBytes: 1)
    }
    #expect(
      try missing(
        [
          "activityObserved bool", "findings[].canCleanUp bool", "findings[].kind string",
          "findings[].kindLabel string", "findings[].pids[] number", "findings[].project string",
          "findings[].projectRoot string", "findings[].reason.kind string",
          "findings[].reason.pid number", "findings[].reason.session string",
          "findings[].reason.since string", "findings[].reasonText string",
          "findings[].residentBytes number", "findings[].session string",
          "findings[].title string", "reclaimableBytes number", "takenAt string",
        ], in: StaleReport(Self.reading, findings: findings, memory: .empty)
      ).isEmpty)
  }

  @Test func `requests and report`() throws {
    let request = CleanupRequest(
      id: "abc12345", createdAt: epoch, requester: Self.session.id, reason: "left over",
      targets: [Self.window.key], status: .done, decidedAt: epoch,
      outcome: CleanupRequest.Outcome(ended: 1, endedByForce: 0, survived: 0, refused: 0))
    let refused = CleanupPlan.Refusal(process: Self.stranger.key, reason: .notYours)
    #expect(
      try missing(
        [
          "createdAt string", "decidedAt string", "id string", "outcome.ended number",
          "outcome.endedByForce number", "outcome.refused number", "outcome.survived number",
          "pids[] number", "reason string", "refused[].pid number", "refused[].reason string",
          "requester string", "status string",
        ].map { "requests[].\($0)" },
        in: RequestsReport(requests: [RequestRow(request, refused: [refused])])
      ).isEmpty)

    let usage = UsageReport(
      totals: [
        UsageTotal(
          project: Self.project, session: Self.session.id, kind: .testRunner, cpuSeconds: 1.5)
      ], peaks: [], titles: [:])
    #expect(
      try missing(
        [
          "cpuSeconds number", "days number", "projects[].cpuSeconds number",
          "projects[].name string", "projects[].root string",
          "sessions[].byKind[].cpuSeconds number",
          "sessions[].byKind[].kind string", "sessions[].cpuSeconds number",
          "sessions[].peakResidentBytes number", "sessions[].project string",
          "sessions[].projectRoot string", "sessions[].session string", "sessions[].title string",
          "since string",
        ], in: UsageRows(usage, days: 7, since: epoch)
      ).isEmpty)
  }
}
