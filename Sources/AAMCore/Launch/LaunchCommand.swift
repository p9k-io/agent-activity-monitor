import Foundation

/// The command line launchd starts an item with.
///
/// Arguments can hold anything, passwords included, so nobody keeps them. This answers a few
/// questions about them and is forgotten.
public struct LaunchCommand {
  /// How many times code for a shell may have such code in it again. Nobody writes any that needs
  /// more.
  private static let deepest = 4

  private let words: [String]
  private let directory: String
  private let home: String?

  /// - Parameters:
  ///   - words: The program and its arguments.
  ///   - directory: Where it starts. launchd starts an item that names none at the root of the
  ///     disk.
  ///   - home: The home folder of whoever it runs for, when somebody knows that.
  public init(_ words: [String], in directory: String? = nil, home: String? = nil) {
    self.words = words
    self.directory = directory ?? "/"
    self.home = home
  }

  /// The path of the script, when the program is an interpreter. Nil when the command line does
  /// not tell, as when it has code in it.
  public var script: String? {
    var words = words[...]
    if words.first?.lastComponent == "env" {
      // It turns into the program that stands behind its options and variables.
      words = words.dropFirst().drop { $0.hasPrefix("-") || $0.contains("=") }
    }
    return Self.script(in: words, from: directory)
  }

  private static func script(in words: ArraySlice<String>, from directory: String?) -> String? {
    guard let program = words.first else { return nil }
    // Read like the command line of the process it becomes.
    let process = ProcessRecord(
      pid: 0, parentPID: 1, groupID: 0, userID: 0, startedAt: .distantPast,
      executablePath: program, arguments: Array(words), workingDirectory: directory,
      cpuTime: .zero, residentBytes: 0, isZombie: false, hasTerminal: false, markers: [:])
    return CommandShape(process).reading.script?.path
  }

  /// What it runs besides its program and its script, by the paths: what stands behind a program
  /// that only passes a command on, such as `caffeinate`, and what the code for a shell runs.
  ///
  /// What nobody can tell for certain is left out, because an argument must not be taken for a
  /// program.
  public var otherPrograms: [String] {
    var known = Set([words.first, script].compactMap(\.self))
    return programs(in: words[...], from: directory).filter { path in
      let isWhole = path.unicodeScalars.allSatisfy { $0.properties.generalCategory != .control }
      return isWhole && known.insert(path).inserted
    }
  }

  /// The paths of all that a command line runs.
  private func programs(
    in words: ArraySlice<String>, from directory: String?, depth: Int = 0
  ) -> [String] {
    var programs: [String] = []
    var words = words
    while let program = words.first {
      // Which file a name without a folder stands for is up to the search path.
      if program.contains("/"), let path = CommandShape.path(to: program, in: directory) {
        programs.append(path)
      }
      guard let command = CommandGrammar.passedOn(by: words) else { break }
      words = command
    }
    guard let code = CommandGrammar.code(in: words) else {
      return programs + [Self.script(in: words, from: directory)].compactMap(\.self)
    }
    guard depth < Self.deepest else { return programs }
    return ShellCode.commands(in: code, from: directory, home: home).reduce(into: programs) {
      $0 += self.programs(in: $1.words[...], from: $1.directory, depth: depth + 1)
    }
  }

  /// Whether it fetches something from the internet or decodes something. Few programs that a person
  /// installed on purpose start like that.
  public var fetchesOrDecodes: Bool {
    // A shell takes a whole script as one argument, so where an argument ends says nothing.
    let text = words.joined(separator: " ")
    guard Self.telling.contains(where: text.containsBytes(of:)) else { return false }
    return text.split { "|;&()`\n".contains($0) }.contains { command in
      let arguments = command.split { " \t\"'\\$={}<>".contains($0) }.map(String.init)
      // The program of a command may be written with its path, but an address is no path.
      let words = Set(arguments.filter { !$0.contains("://") }.map(\.lastComponent))
      return !words.isDisjoint(with: ["curl", "wget"]) && !Self.asksOnlyThisMac(arguments)
        || words.contains("base64") && !words.isDisjoint(with: ["-d", "-D", "--decode"])
        || words.isSuperset(of: ["osascript", "-e"]) && text.containsBytes(of: "http")
    }
  }

  /// Whether every address in it is one of this Mac. Many a server is asked for something like that
  /// again and again, and nothing is downloaded.
  private static func asksOnlyThisMac(_ arguments: [String]) -> Bool {
    let own = /(\w+:\/\/)?([^\/@]*@)?(localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\])([:\/?#].*)?/
    let areOwn = arguments.map { $0.wholeMatch(of: own) != nil }
    return areOwn.contains(true)
      && !zip(arguments, areOwn).contains { $0.contains("://") && !$1 }
  }

  /// Without one of these in it, a command line need not be taken apart.
  private static let telling = ["curl", "wget", "base64", "osascript"]
}
