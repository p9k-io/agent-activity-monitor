import AAMCore
import AAMPlatform
import ArgumentParser
import Foundation

struct Why: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Explain one process: what it is, whom it belongs to and what ending it comes to.",
    discussion: "It measures for one second. It ends with 1 when no such process runs."
  )

  @Argument(help: "The identifier of the process.")
  var pid: Int32

  @OptionGroup var output: OutputOptions

  func run() throws {
    guard let report = WhyReport(pid: pid, in: .system()) else {
      throw failure("there is no process \(pid).")
    }
    if output.json {
      try printJSON(report)
    } else {
      printText(report.text)
    }
  }
}

/// What `aam why` tells. Its JSON is the row of the process.
struct WhyReport: Encodable {
  private let row: ProfileRow
  /// The same for a person.
  let text: String

  /// Nil when no such process runs.
  ///
  /// - Parameters:
  ///   - interval: How long to measure what it uses, in seconds.
  ///   - home: The home folder of the person. A path in it is short in the text.
  init?(
    pid: Int32, in monitor: Monitor, over interval: TimeInterval = 1,
    home: String = NSHomeDirectory()
  ) {
    // Who is connected to it, whether it keeps the Mac awake and whether a virtual machine may run
    // in it come with the sockets. A Verdict without them would not be the one the app shows.
    let sample = monitor.sample(over: interval, detail: [.sockets, .profiles], signatureOf: pid)
    guard let profile = sample.profiles.first(where: { $0.process.pid == pid }) else { return nil }
    row = ProfileRow(profile, names: ProfileRow.names(of: sample.profiles))

    let facts =
      [ProcessFact("What it is", profile.whatItIs)]
      + profile.facts(
        among: sample.profiles, in: sample.observation.tree, now: sample.takenAt, home: home)
      + profile.oddities.map { ProcessFact("Worth a look", $0.explanation) }
    let width = facts.map(\.label.count).max() ?? 0
    let head = ["\(profile.program.label) (\(pid))"] + profile.verdict.lines
    let lines =
      head + [""]
      + facts.flatMap { fact in
        [(fact.label, fact.text)] + (fact.note.map { [("", $0)] } ?? [])
      }
      .map { "\($0.padded(to: width))  \($1)" }
    // There are names in most of them. What follows a line break in one would look like a line
    // of its own.
    text = lines.map(ShellText.printable).joined(separator: "\n")
  }

  func encode(to encoder: any Encoder) throws {
    try row.encode(to: encoder)
  }
}

extension Verdict {
  /// The Verdict in words, with what would be lost and what is better than ending it.
  fileprivate var lines: [String] {
    ["\(kind.label). \(reason)"]
      + [lost, command.map { "Better than ending it: \($0)" }]
      .compactMap(\.self)
  }
}
