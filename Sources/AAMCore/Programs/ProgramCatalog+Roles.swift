/// Programs that play a part for others, by `Program.name` unless a list says otherwise.
///
/// The Verdict goes by these lists, so each of them is a closed one: what is not in it is not
/// guessed to be like those that are.
extension ProgramCatalog {
  /// Shells and package runners, by the interpreter they are. They only hand on what they were told
  /// to run, and end with it.
  static let messengers: Set<String> = [
    "sh", "bash", "zsh", "dash", "ksh", "fish", "pwsh", "npm", "npx", "pnpm", "pnpx", "yarn",
    "bunx", "uv", "uvx",
  ]

  /// They keep terminals open when nobody looks at them, and a person can come back to those at any
  /// time.
  static let terminalServers: Set<String> = ["tmux", "screen", "zellij", "abduco", "dtach"]

  /// What runs the code of a notebook, by `Program.label`. Nobody else knows the results that were
  /// not saved.
  static let notebooks: Set<String> = ["Jupyter · notebook"]

  /// The programs of the Harnesses. They read what their tools print.
  static let harnesses: Set<String> = ["Claude Code", "Codex", "OpenCode", "opencode-pty"]

  /// They search, rearrange, show or write down what they read, and have nothing to do once there
  /// is nothing more to come.
  static let filters: Set<String> = [
    "tee", "cat", "head", "tail", "sort", "uniq", "cut", "tr", "wc", "nl", "tac", "rev", "fold",
    "fmt", "paste", "column", "grep", "egrep", "fgrep", "ripgrep", "sed", "awk", "mawk", "jq", "ts",
    "less", "more", "pino-pretty", "bunyan",
    // Homebrew puts a letter in front of those that macOS has as well.
    "gtee", "gcat", "ghead", "gtail", "gsort", "guniq", "gcut", "gtr", "gwc", "gnl", "gtac",
    "gfold", "gfmt", "gpaste", "ggrep", "gegrep", "gfgrep", "gsed", "gawk",
  ]

  /// The process managers that start everything with their own environment. The marker of a Session
  /// in there tells who has started the manager, and nothing about who has added a program since.
  /// The others hand on the environment of whoever asks.
  static let sharingEnvironment: Set<String> = ["supervisord"]

  /// The command that has a process manager stop one of the programs it runs, and not start it
  /// again. PM2 and supervisord go by names that nobody can see from outside, so a person has to
  /// put that in.
  ///
  /// - Parameter pid: The process the manager has started itself. forever goes by that.
  static func command(for processManager: String, toStop pid: Int32) -> String? {
    switch processManager {
    case "PM2": "pm2 stop <name>"
    case "supervisord": "supervisorctl stop <name>"
    case "forever": "forever stop \(pid)"
    default: nil
    }
  }

  /// Whether something below a window of a Harness is the server that window has for itself. The
  /// two talk over what the server reads and writes. One that others can come to may work for
  /// anybody.
  func isOwnServer(_ process: ProcessRecord, of harness: HarnessID) -> Bool {
    guard process.arguments.contains("--stdio") else { return false }
    let program = program(of: process)
    return program.name == harness.label && program.part == "server"
  }

  /// Whether it only hands on what it was told to run, and ends with it.
  func isMessenger(_ process: ProcessRecord) -> Bool {
    facts(about: process).interpreter.map(Self.messengers.contains) == true
  }

  /// Whether it starts again whatever it has started. A package runner is called what it runs, as
  /// in `uv run supervisord`, and does nothing of the kind itself.
  func isProcessManager(_ process: ProcessRecord) -> Bool {
    Self.processManagers.contains(program(of: process).name) && !isMessenger(process)
  }
}
