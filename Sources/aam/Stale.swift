import AAMCore
import AAMPlatform
import ArgumentParser

struct Stale: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List what is no longer needed and why.",
    discussion: """
      Idle dev servers and idle helpers are judged only after the Agent Activity Monitor app has \
      watched them, because that takes knowing over time what they use.
      """
  )

  @OptionGroup var output: OutputOptions

  func run() throws {
    let monitor = Monitor.system()
    let look = monitor.look()
    let report = StaleReport(
      look.observation, findings: monitor.findings(in: look), memory: look.memory)
    if output.json {
      try printJSON(report)
    } else {
      printText(report.text(now: look.observation.snapshot.takenAt))
    }
  }
}
