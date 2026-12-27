import AAMCore
import Foundation
import Testing

/// How the thresholds for Stale are written down, for the command line tool to read.
struct StaleThresholdsTests {
  @Test func `thresholds are written in seconds`() throws {
    let thresholds = StaleThresholds(
      idleSession: .seconds(5400), idleDevServer: .milliseconds(500), orphan: .seconds(60),
      quietProject: .seconds(3600))

    let written = try JSONEncoder().encode(thresholds)

    #expect(
      try JSONDecoder().decode([String: Double].self, from: written)
        == ["idleSession": 5400, "idleDevServer": 0.5, "orphan": 60, "quietProject": 3600])
    #expect(try JSONDecoder().decode(StaleThresholds.self, from: written) == thresholds)
  }

  @Test func `a threshold another version did not write has its default`() throws {
    let read = try JSONDecoder().decode(
      StaleThresholds.self, from: Data(#"{"orphan": 60, "somethingNew": true}"#.utf8))

    #expect(read == StaleThresholds(orphan: .seconds(60)))
  }
}
