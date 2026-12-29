import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam stale` says about how much it could judge.
struct StaleReportTests {
  let server = ProcessRecord.make(100, path: "/opt/bin/node")
  let gone = ProcessRecord.make(200, path: "/opt/bin/node")

  func report(knowing processes: ProcessRecord...) -> StaleReport {
    var memory = Memory.empty
    memory.activityAsOf = epoch
    for process in processes {
      memory.activity[process.key] = Memory.Activity(lastBusyAt: epoch, isExact: true)
    }
    let source = ScriptedSource([.of(server)])
    return StaleReport(
      Observer(source: source, adapters: []).observe(), findings: [], memory: memory)
  }

  @Test func `activity is observed when that of at least one running process is known`() throws {
    func observed(_ report: StaleReport) throws -> JSONValue? {
      try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(report))[
        "activityObserved"]
    }

    #expect(try observed(report(knowing: server, gone)) == .bool(true))
    #expect(try observed(report(knowing: gone)) == .bool(false))
    #expect(try observed(report()) == .bool(false))
  }

  @Test func `a finding without a Project keeps both keys, with nothing in them`() throws {
    let helper = StaleFinding(
      kind: .idleHelper, reason: .helperIdle(since: epoch, startsAgain: "the next build starts it"),
      title: "Gradle daemon", project: nil, session: nil, processes: [server.key], memoryBytes: 5)
    let report = StaleReport(
      Observer(source: ScriptedSource([.of(server)]), adapters: []).observe(),
      findings: [helper], memory: .empty)

    let json = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(report))
    let row = try #require(json["findings"]?.array?.first)

    #expect(row["kind"] == .string("idleHelper"))
    #expect(row["project"] == .string(""))
    #expect(row["projectRoot"] == .string(""))
    #expect(row["reason"]?["kind"] == .string("helperIdle"))
    #expect(row["reason"]?["since"] != nil)
    #expect(row["reasonText"] == .string("no work for 0s, the next build starts it"))
    let line = report.text(now: epoch).split(separator: "\n").first { $0.contains("Gradle") }
    #expect(line?.split(separator: " ", omittingEmptySubsequences: true).contains("–") == true)
  }

  @Test func `a person is told when no dev server or helper could be judged, and only then`() {
    let hint = "Idle dev servers and idle helpers are judged only after the app has watched them."

    #expect(report().text(now: epoch).contains(hint))
    #expect(!report(knowing: server).text(now: epoch).contains(hint))
  }
}
