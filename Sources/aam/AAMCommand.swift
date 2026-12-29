import AAMCore
import ArgumentParser

@main
struct AAMCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "aam",
    abstract:
      "Shows what loads this Mac, which AI coding agent session it is for, and what can go.",
    discussion: """
      aam only reads and never ends a process. The Agent Activity Monitor app does that, and only \
      when a person has approved it: in its dialog, or by switching on a Cleanup rule.
      """,
    version: AAM.version,
    subcommands: [
      Top.self, Why.self, Ports.self, Sessions.self, Processes.self, Culprits.self, Stale.self,
      Mine.self, RequestCleanup.self, Requests.self, Report.self, MCP.self,
    ]
  )
}

/// Options every reporting command shares.
struct OutputOptions: ParsableArguments {
  @Flag(name: .long, help: "Print JSON instead of a table.")
  var json = false
}
