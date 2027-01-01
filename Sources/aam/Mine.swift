import AAMCore
import AAMPlatform
import ArgumentParser
import Foundation

struct Mine: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Show the Session this command runs in and what is attributed to it.",
    discussion: "The Session is found from the process tree, not from anything the caller says."
  )

  @OptionGroup var output: OutputOptions

  func run() throws {
    let observation = Monitor.system().look().observation
    guard let group = observation.inventory.session(owning: getpid()) else {
      throw failure("this command is not running in a Session.")
    }
    let report = MineReport(
      takenAt: observation.snapshot.takenAt, group: group,
      catalog: .learned(observation.snapshot.processes))
    if output.json {
      try printJSON(report)
    } else {
      printText(report.text(now: observation.snapshot.takenAt))
    }
  }
}
