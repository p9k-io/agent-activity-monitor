import AAMCore
import AAMPlatform
import ArgumentParser
import Foundation

struct Culprits: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Rank what is consuming CPU right now and say whom it belongs to.")

  @OptionGroup var output: OutputOptions

  @Option(name: .long, help: "Seconds to measure CPU use over.")
  var interval: Double = 1.0

  @Option(name: .long, help: "CPU use, in percent of one core, from which something is listed.")
  var threshold: Double = 25

  func validate() throws {
    guard interval > 0 else {
      throw ValidationError("--interval must be greater than zero.")
    }
  }

  func run() throws {
    let report = CulpritsReport(in: .system(), over: interval, above: threshold)
    if output.json {
      try printJSON(report)
    } else {
      printText(report.table)
    }
  }
}

extension CulpritsReport {
  /// Measures for `interval` seconds. `threshold` is in percent of one core.
  init(in monitor: Monitor, over interval: TimeInterval = 1, above threshold: Double = 25) {
    let sample = monitor.sample(over: interval)
    self.init(
      sample.observation, intervalSeconds: interval,
      culprits: CulpritRanker(threshold: threshold).culprits(among: sample.groups))
  }
}
