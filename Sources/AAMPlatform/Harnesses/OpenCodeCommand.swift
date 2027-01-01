import Foundation

/// What a process of OpenCode was started to do.
///
/// Arguments can hold anything, a prompt as well, so nobody keeps them. This answers a few
/// questions about them and is forgotten.
struct OpenCodeCommand {
  enum Role: Equatable {
    /// A person or a script talks to it.
    case window
    /// An editor talks to it, about any number of conversations and until it closes the connection.
    case editor
    /// Works for the one of these that started it and for nobody else.
    case ownServer
    /// Works for whoever connects to it. The shared one is started again when it is gone.
    case engine(comesBack: Bool)
    /// Any other command, over in a moment or of no conversation.
    case other
  }

  let role: Role
  /// The conversation it was started to go on with.
  let conversation: String?
  /// The address of the server it was told to connect to.
  let server: String?
  /// The options a window needs again when its conversation is opened anew.
  let kept: [String]

  /// The options whose value is the next word. It must not pass for a command.
  private static let valued: Set<String> = [
    "--session", "-s", "--server", "--prompt", "-p", "--log-level", "--completions", "--model",
    "-m", "--agent", "--format", "--file", "-f", "--title", "--replay-limit",
  ]
  /// The commands that are neither a window nor a server. Any other first word is a folder.
  private static let others: Set<String> = [
    "api", "auth", "debug", "login", "machine", "mcp", "models", "pair", "plugin",
    "reload", "service", "session", "stats", "uninstall", "update", "upgrade",
  ]
  /// The options that make any command tell something about the program instead of doing its work.
  private static let questions: Set<String> = [
    "--version", "-v", "--help", "-h", "--wizard", "--completions",
  ]
  /// The options that are kept, by every name they have. OpenCode tells nobody about the last two.
  private static let keptOptions = [
    "--standalone": "--standalone", "--auto": "--auto", "--yolo": "--auto",
    "--dangerously-skip-permissions": "--auto",
  ]

  /// Nil when the system did not tell the arguments.
  init?(_ arguments: ArraySlice<String>) {
    guard !arguments.isEmpty else { return nil }
    var command: String?
    var values: [String: String] = [:]
    var options: [String] = []
    var words = arguments.dropFirst()
    // Behind two dashes nothing is an option or a command any more.
    while let word = words.popFirst(), word != "--" {
      guard word.hasPrefix("-") else {
        command = command ?? word
        continue
      }
      let parts = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      let name = String(parts[0])
      if parts.count == 2 {
        values[name] = String(parts[1])
      } else if Self.valued.contains(name) {
        values[name] = words.popFirst() ?? ""
      } else {
        options.append(name)
      }
    }
    role =
      if !Self.questions.isDisjoint(with: options + values.keys) {
        .other
      } else if command == "serve" {
        options.contains("--stdio")
          ? .ownServer : .engine(comesBack: options.contains("--service"))
      } else if command == "acp" {
        options.contains("--login") ? .other : .editor
      } else if let command, Self.others.contains(command) {
        .other
      } else {
        .window
      }
    let told = values["--session"] ?? values["-s"]
    // With this option it goes on in a copy, and nobody knows yet which one that is.
    conversation = options.contains("--fork") || told?.isEmpty == true ? nil : told
    server = values["--server"]
    kept = options.compactMap { Self.keptOptions[$0] }.reduce(into: []) { kept, option in
      if !kept.contains(option) { kept.append(option) }
    }
  }

  /// Whether the server it was told to connect to is one of this Mac, as far as the address says.
  var namesThisMac: Bool {
    guard let server else { return true }
    let address = server.contains("://") ? server : "http://" + server
    let host = URLComponents(string: address)?.host?.trimmingCharacters(in: ["[", "]"])
    return ["localhost", "127.0.0.1", "::1", "0.0.0.0"].contains(host?.lowercased())
  }
}
