import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam ps` tells about processes that belong to a Project and to none of its Sessions. They
/// are made up.
struct LooseProcessesTests {
  static let window = ProcessRecord.make(100, path: "/opt/bin/claude", rss: 9 << 20)
  static let left = ProcessRecord.make(200, path: "/opt/bin/example-left", footprint: 3 << 20)
  static let server = ProcessRecord.make(201, path: "/opt/bin/example-server", rss: 5 << 20)
  static let lost = ProcessRecord.make(202, path: "/opt/bin/example-lost", rss: 1 << 20)

  static func report() throws -> ProcessesReport {
    let observed = Observer(
      source: ScriptedSource([.of(window, left, server, lost)]), adapters: [ClaudeLike()]
    ).observe()
    let session = SessionInventory(
      session: try #require(observed.sessions.first),
      processes: [AttributedProcess(process: window, evidence: .tree, kind: .harness)])
    let inventory = Inventory(
      takenAt: epoch,
      projects: [
        ProjectInventory(
          project: Project(root: "/work/alpha"), sessions: [session],
          loose: [
            AttributedProcess(process: left, evidence: .remembered, kind: .other, isOrphan: true),
            AttributedProcess(process: server, evidence: .inferred, kind: .devServer),
            AttributedProcess(
              process: lost, evidence: .tagged, kind: .other, isOwnerUnknown: true),
          ])
      ], unattributed: [])
    return ProcessesReport(
      Reading(
        snapshot: observed.snapshot, sessions: observed.sessions, inventory: inventory),
      includeUnattributed: false)
  }

  static func json() throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(report()).utf8))
  }

  func keys(_ value: JSONValue?) -> [String]? {
    guard case .object(let values) = value else { return nil }
    return values.keys.sorted()
  }

  static let keysOfProcess = [
    "evidence", "executablePath", "memoryBytes", "name", "parentPID", "pid", "program",
    "residentBytes", "startedAt",
  ]

  @Test func `they are listed with their Project, and with why they are in no Session`() throws {
    let project = try #require(try Self.json()["projects"]?.array?.first)
    let loose = try #require(project["loose"]?.array)

    #expect(loose.map { $0["pid"] } == [200, 201, 202].map(JSONValue.integer))
    #expect(loose.map { $0["isOrphan"] } == [true, false, false].map(JSONValue.bool))
    #expect(loose.map { $0["isOwnerUnknown"] } == [false, false, true].map(JSONValue.bool))
    #expect(loose.first?["evidence"] == .string("remembered"))
    #expect(loose.first?["memoryBytes"] == .integer(3 << 20))
    #expect(
      keys(loose.first)
        == (Self.keysOfProcess + ["isOrphan", "isOwnerUnknown", "isZombie"]).sorted())
  }

  @Test func `everything that was there before is there as it was`() throws {
    let report = try Self.json()
    let project = try #require(report["projects"]?.array?.first)
    let session = try #require(project["sessions"]?.array?.first)

    #expect(keys(report) == ["engines", "projects", "takenAt", "unattributedCount"])
    #expect(keys(project) == ["loose", "name", "root", "sessions"])
    #expect(keys(session) == ["processes", "session"])
    #expect(
      keys(session["processes"]?.array?.first) == (Self.keysOfProcess + ["isZombie"]).sorted())
  }

  @Test func `a person reads them below the Sessions of the Project`() throws {
    let lines = try Self.report().text.split(separator: "\n").map(String.init)

    let start = try #require(lines.firstIndex(of: "  in no Session"))
    #expect(start > (lines.firstIndex { $0.contains("claude-code") } ?? .max))
    #expect(
      lines[(start + 2)...(start + 4)].map { $0.split(separator: /\s{2,}/).map(String.init) }
        == [
          ["200", "remembered", "example-left (left behind)", Format.memory(3 << 20)],
          ["201", "inferred", "example-server", Format.memory(5 << 20)],
          ["202", "tagged", "example-lost (Session unknown)", Format.memory(1 << 20)],
        ])
  }
}
