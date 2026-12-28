import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam culprits --json` says, for the scripts and agents that read it. The processes are
/// made up.
struct CulpritsReportTests {
  let claude = ProcessRecord.make(100, path: "/opt/bin/claude")
  let server = ProcessRecord.make(
    200, path: "/opt/bin/node", arguments: ["node", "node_modules/.bin/vite"], terminal: false)
  let browser = ProcessRecord.make(
    300, path: "/Applications/Example Browser.app/Contents/MacOS/Example Browser", cwd: "/",
    terminal: false)
  let machine = ProcessRecord.make(
    600, path: "/usr/libexec/com.apple.Virtualization.VirtualMachine", cwd: "/", terminal: false)
  let service = ProcessRecord.make(700, path: "/opt/bin/opencode", cwd: "/", terminal: false)

  /// All of them, from the heaviest.
  func report() -> CulpritsReport {
    let source = ScriptedSource([.of(claude, server, browser, machine, service)])
    let observed = Observer(source: source, adapters: [ClaudeLike()]).observe()
    let inventory = Attributor().inventory(
      of: observed.snapshot, sessions: observed.sessions,
      engines: [Engine(root: service.key, harness: .openCode, comesBack: true)])
    let culprits = CulpritRanker().culprits(
      in: inventory,
      usage: Usage([
        claude.key: 90, server.key: 80, browser.key: 70, machine.key: 60, service.key: 50,
      ]),
      inducedLoad: VirtualMachineLinker(files: DeclaredOpenFiles()).inducedLoad(
        in: observed.snapshot))
    return CulpritsReport(observed, intervalSeconds: 1, culprits: culprits)
  }

  /// The rows a script reads.
  func rows() throws -> [JSONValue] {
    let json = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(report()))
    return try #require(json["culprits"]?.array)
  }

  @Test func `a Culprit belongs to a Session, to a Project or to nobody`() throws {
    let nobody = JSONValue.object(["kind": .string("none")])

    #expect(
      try rows().map { $0["owner"] } == [
        .object([
          "kind": .string("session"), "session": .string("claude-code:s-100"),
          "project": .string("/work/alpha"),
        ]),
        .object(["kind": .string("project"), "project": .string("/work/alpha")]),
        nobody, nobody, nobody,
      ])
  }

  @Test func `the table says so in the last column`() {
    let lines = report().table.split(separator: "\n")

    let last = ["BELONGS TO", "Session in alpha", "Project alpha", "-", "-", "-"]
    #expect(lines.count == last.count)
    #expect(zip(lines, last).allSatisfy { $0.hasSuffix("  \($1)") })
  }

  @Test func `a Culprit has the keys it always had`() throws {
    for row in try rows() {
      guard case .object(let values) = row else {
        Issue.record("A Culprit is no object.")
        continue
      }
      #expect(
        values.keys.sorted() == [
          "cpuPercent", "memoryBytes", "owner", "pids", "residentBytes", "title",
        ])
    }
  }
}
