/// Programs that get a whole command line and have it run. This is for whoever wants to know what
/// that is in the end. The name a process goes by does not depend on it.
extension CommandGrammar {
  /// They run the rest of their command line under other conditions, and do nothing else.
  private static let passing: [String: CommandGrammar] = [
    "env": CommandGrammar(expects: .file, valueLetters: "uP", codeLetters: "SC"),
    "nohup": CommandGrammar(expects: .file),
    "nice": CommandGrammar(expects: .file, valueLetters: "n"),
    "time": CommandGrammar(expects: .file, valueLetters: "o"),
    "caffeinate": CommandGrammar(expects: .file, valueLetters: "tw"),
    // Whoever gives it a process identifier has something done that runs already.
    "taskpolicy": CommandGrammar(expects: .file, valueLetters: "PScdgjlmpt"),
    "sudo": CommandGrammar(expects: .file, valueLetters: "CDRTUacghprtu", codeLetters: "el"),
    "arch": CommandGrammar(
      expects: .file, hasLongSingleDash: true, valueOptions: ["-arch", "-d", "-e"],
      listsAllValues: true),
    // Those of a shell. With `-v`, `command` only tells what a name stands for.
    "exec": CommandGrammar(expects: .file, valueLetters: "a"),
    "command": CommandGrammar(expects: .file, codeLetters: "vV"),
    "builtin": CommandGrammar(expects: .file),
  ]

  private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish"]

  /// The command line that a program only passes on. Nil when it does something else with it, and
  /// when nobody can tell where it begins.
  static func passedOn(by words: ArraySlice<String>) -> ArraySlice<String>? {
    guard let grammar = words.first.flatMap({ passing[$0.lastComponent] }) else { return nil }
    var words = words.dropFirst()
    while let word = words.first {
      let isOption = word.hasPrefix("-")
      guard isOption || word.contains("=") else { return words }
      words = words.dropFirst()
      // A variable, or the end of the options.
      guard isOption, word != "--" else { continue }
      switch grammar.role(of: word) {
      case .alone: break
      case .value: words = words.dropFirst()
      case .file, .module, .code, .unknown: return nil
      }
    }
    return nil
  }

  /// The code a command line gives to a shell. Nil when it is in a file, or when there is none.
  static func code(in words: ArraySlice<String>) -> String? {
    guard let program = words.first else { return nil }
    // It puts its arguments together and reads them again.
    if program == "eval" { return words.dropFirst().joined(separator: " ") }
    let family = family(of: program.lastComponent)
    guard shells.contains(family), let grammar = of(family) else { return nil }
    var words = words.dropFirst()
    // The option says that the first word behind all of them is code, and not the name of a file.
    var isCode = false
    while let word = words.popFirst() {
      guard word.hasPrefix("-") || word.hasPrefix("+") else { return isCode ? word : nil }
      if word == "--" { return isCode ? words.first : nil }
      if word.hasPrefix("--") {
        switch grammar.role(of: word) {
        case .code:
          if let sign = word.firstIndex(of: "=") { return String(word[sign...].dropFirst()) }
          isCode = true
        case .value: words = words.dropFirst()
        default: break
        }
      } else {
        isCode = isCode || word.hasPrefix("-") && word.contains("c")
        // Each of these letters takes a word of its own: `-ceuo pipefail`.
        words = words.dropFirst(word.filter(grammar.valueLetters.contains).count)
      }
    }
    return nil
  }
}
