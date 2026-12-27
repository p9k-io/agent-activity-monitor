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

  @Test func `a person is told when no dev server could be judged, and only then`() {
    let hint = "Idle dev servers are judged only after the app has watched them."

    #expect(report().text(now: epoch).contains(hint))
    #expect(!report(knowing: server).text(now: epoch).contains(hint))
  }
}
