import Foundation

/// The command line launchd starts an item with.
///
/// Arguments can hold anything, passwords included, so nobody keeps them. This answers two
/// questions about them and is forgotten.
public struct LaunchCommand {
  private let words: [String]
  private let directory: String

  /// - Parameters:
  ///   - words: The program and its arguments.
  ///   - directory: Where it starts. launchd starts an item that names none at the root of the
  ///     disk.
  public init(_ words: [String], in directory: String? = nil) {
    self.words = words
    self.directory = directory ?? "/"
  }

  /// The path of the script, when the program is an interpreter. Nil when the command line does
  /// not tell, as when it has code in it.
  public var script: String? {
    var words = words[...]
    if words.first?.lastComponent == "env" {
      // It turns into the program that stands behind its options and variables.
      words = words.dropFirst().drop { $0.hasPrefix("-") || $0.contains("=") }
    }
    guard let program = words.first else { return nil }
    // Read like the command line of the process it becomes.
    let process = ProcessRecord(
      pid: 0, parentPID: 1, groupID: 0, userID: 0, startedAt: .distantPast,
      executablePath: program, arguments: Array(words), workingDirectory: directory,
      cpuTime: .zero, residentBytes: 0, isZombie: false, hasTerminal: false, markers: [:])
    return CommandShape(process).reading.script?.path
  }

  /// Whether it fetches something from the internet, or unpacks or puts together what it runs. Few
  /// programs that a person installed on purpose start like that.
  public var fetchesOrDecodes: Bool {
    // A shell takes a whole script as one argument, so where an argument ends says nothing.
    let text = words.joined(separator: " ")
    guard Self.telling.contains(where: text.containsBytes(of:)) else { return false }
    return text.split { "|;&()`\n".contains($0) }.contains { command in
      // The program of a command may be written with its path, but an address is no path.
      let words = Set(
        command.split { " \t\"'\\$={}<>".contains($0) }.map(String.init)
          .filter { !$0.contains("://") }.map(\.lastComponent))
      return !words.isDisjoint(with: ["curl", "wget", "eval"])
        || words.contains("base64") && !words.isDisjoint(with: ["-d", "-D", "--decode"])
        || words.isSuperset(of: ["osascript", "-e"]) && text.containsBytes(of: "http")
    }
  }

  /// Without one of these in it, a command line need not be taken apart.
  private static let telling = ["curl", "wget", "eval", "base64", "osascript"]
}
