/// How one interpreter or package runner reads its own command line, as far as it takes to tell
/// the program it was asked to run from the options around it.
struct CommandGrammar: Sendable {
  /// What the first word that is no option names.
  enum Expected {
    case file
    /// A class with its package, `org.example.Main`.
    case type
    /// A program that was installed, `npx vite`, or a file.
    case package
    /// A script of a package or a command of the runner itself: `pnpm dev`, `uv sync`.
    case task
    /// A file when it looks like one, a task otherwise.
    case fileOrTask
    /// Something to pass over, `yarn workspace web`.
    case nothing
    /// Code.
    case code
  }

  /// Which words are scripts of the package in the working directory even without `run`.
  enum PackageScripts {
    /// The runner knows no such scripts.
    case none
    case only(Set<String>)
    /// Every word that is no command of the package manager.
    case allBut(Set<String>)
  }

  /// What an option does to the words after it.
  enum Role: Equatable {
    /// Nothing. It is a switch, or its value is in the same word.
    case alone
    /// The next word is its value.
    case value
    /// It names the file to run, `java -jar`, in the same word or in the next one.
    case file(String?)
    /// It names a module to run, `python -m`, in the same word or in the next one.
    case module(String?)
    /// What follows is code, or the program comes from somewhere else.
    case code
    case unknown
  }

  var expects: Expected
  /// Shells can turn options off with `+`. Elixir has switches such as `+iex`.
  var acceptsPlus = false
  /// Whether `--` introduces a literal script when this grammar expects a file.
  var fileAfterDoubleDash = false
  /// Words that may stand before the program, and what comes after them: `npm exec`, `bun run`.
  var verbs: [String: Expected] = [:]
  /// Those among them that nobody writes when they talk about it: `pnpm run dev` is `pnpm dev`.
  var silentVerbs: Set<String> = []
  var packageScripts = PackageScripts.none
  /// Scripts it runs that have a name for each thing they do, and take it as their first argument.
  /// A person knows them by both, `mix phx.server`.
  var taskScripts: Set<String> = []
  /// What the address of a package begins with, `npm:vite`.
  var packageSchemes: [String] = []
  /// Whether a program of a package can be named behind it, `dart run example:serve`.
  var namesProgramsOfPackages = false
  /// Whether it hands a word on to a shell, so that one word can be a whole command line.
  var passesWordsToShell = false
  /// Whether a word that begins with `@` is a file with more arguments.
  var readsArgumentFiles = false

  /// Single letters that take the rest of their word as a value, or else the next word. Letters
  /// can be joined behind one dash, `python -um tool`.
  var valueLetters = ""
  /// Single letters that take only the rest of their word.
  var attachedLetters = ""
  /// Single letters that take only these characters. The letter behind them counts again, as in
  /// `perl -0777ne`.
  var limitedLetters: [Character: String] = [:]
  var fileLetters = ""
  var moduleLetters = ""
  var codeLetters = ""
  /// Single letters that take nothing. Nil when that is every letter not listed above.
  var switchLetters: String?
  /// Whether a letter for code means code wherever it stands, even behind one that takes a value.
  /// That is how shells are called.
  var isShell = false
  /// Whether a letter always takes the next word and leaves the letters behind it alone, as in
  /// `bash -eoc pipefail '…'`.
  var takesNextWords = false
  /// Whether a single dash starts a whole word, as in `java -jar`, and not letters.
  var hasLongSingleDash = false
  /// Whether options can be written in any case and with one dash, with two or with a slash.
  var isPowerShell = false

  var valueOptions: Set<String> = []
  /// With a sign at its end, `--file=`, an option takes the file only behind that.
  var fileOptions: Set<String> = []
  var moduleOptions: Set<String> = []
  var codeOptions: Set<String> = []
  var switches: Set<String> = []
  /// What the names of switches begin with, `--no-`.
  var switchPrefixes: Set<String> = []
  /// Whether an option that is not listed stands alone.
  var listsAllValues = false

  /// Whether a word is a script that the package in the working directory defines.
  func isPackageScript(_ word: String, afterVerb isNamed: Bool) -> Bool {
    switch packageScripts {
    case .none: false
    case .only(let names): isNamed || names.contains(word)
    case .allBut(let commands): isNamed || !commands.contains(word)
    }
  }

  /// Whether a word is an option, and neither a program nor an argument of one.
  func isOption(_ word: String) -> Bool {
    if word.hasPrefix("-") || acceptsPlus && word.hasPrefix("+") { return true }
    // Anything else behind a slash is a path.
    return isPowerShell && word.hasPrefix("/") && role(of: word) != .unknown
  }

  func role(of word: String) -> Role {
    let word = isPowerShell ? "-" + word.lowercased().drop { "-/".contains($0) } : word
    let option = String(word.prefix { $0 != "=" })
    let value = option.count < word.count ? String(word.dropFirst(option.count + 1)) : nil
    if codeOptions.contains(option) { return .code }
    if fileOptions.contains(option) || value != nil && fileOptions.contains(option + "=") {
      return .file(value)
    }
    if moduleOptions.contains(option) { return .module(value) }
    if valueOptions.contains(option) { return value == nil ? .value : .alone }
    if switches.contains(option) || switchPrefixes.contains(where: option.hasPrefix) {
      return .alone
    }
    if !hasLongSingleDash, !word.hasPrefix("--") { return role(ofLetters: word.dropFirst()) }
    // Many programs understand an option that is cut short, `--comm`.
    if codeOptions.contains(where: { $0.hasPrefix(option) }) { return .code }
    return value != nil || listsAllValues ? .alone : .unknown
  }

  private func role(ofLetters letters: Substring) -> Role {
    func hasCode(_ letters: Substring) -> Bool { letters.contains(where: codeLetters.contains) }

    if isShell, hasCode(letters) { return .code }
    var rest = letters
    var values = 0
    while let letter = rest.popFirst() {
      if codeLetters.contains(letter) { return .code }
      if fileLetters.contains(letter) { return .file(rest.isEmpty ? nil : String(rest)) }
      if moduleLetters.contains(letter) { return .module(rest.isEmpty ? nil : String(rest)) }
      if valueLetters.contains(letter) {
        if !takesNextWords || rest.isEmpty && values == 0 { return rest.isEmpty ? .value : .alone }
        values += 1
      } else if attachedLetters.contains(letter) {
        // Whoever writes `perl -pie 's/a/b/'` means code, and gets an ending for the old file.
        return hasCode(rest) ? .code : .alone
      } else if let taken = limitedLetters[letter] {
        rest = rest.drop(while: taken.contains)
      } else if letter == ":" || letter == "=" {
        // The value of the letter before it: `perl -d:Trace`, `ruby -W:no-deprecated`.
        return .alone
      } else if let switchLetters, !switchLetters.contains(letter) {
        return hasCode(rest) ? .code : .unknown
      }
    }
    switch values {
    case 0: return .alone
    case 1: return .value
    default: return .unknown
    }
  }
}

extension CommandGrammar {
  /// The interpreter or runner behind a name: `python3.14`, `Python` and `python` are one, and so
  /// are `-zsh`, which is how a login shell is called, and `zsh`.
  static func family(of name: String) -> String {
    let name = name.withoutPackaging
    if let alias = aliases[name] { return alias }
    let bare = name.hasPrefix("-") ? name.dropFirst() : name[...]
    let letters = bare.prefix { $0.isLetter || $0 == "-" }
    let version = bare[letters.endIndex...]
    let isVersion = version.allSatisfy { $0.isNumber || $0 == "." || $0 == "t" }
    guard isVersion, version.isEmpty || version.first?.isNumber == true else {
      return bare.lowercased()
    }
    return (letters.hasSuffix("-") ? letters.dropLast() : letters).lowercased()
  }

  static func of(_ family: String) -> CommandGrammar? { interpreters[family] ?? runners[family] }

  /// What is called by another file as well, such as the one its package starts it with. R counts
  /// only as it is written here, because somebody may have a script called `r`.
  private static let aliases = [
    "nodejs": "node", "npm-cli": "npm", "npx-cli": "npx", "npm/npx-cli": "npx",
    "pnpm/pnpx": "pnpx",
    "corepack/npm": "npm", "corepack/pnpm": "pnpm", "corepack/yarn": "yarn", "yarnpkg": "yarn",
    "R": "R", "Rscript": "Rscript", "dartvm": "dart",
  ]

  /// Long lists of options, written as text.
  static func options(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
  }

  /// Options that can be cut short, with a bar behind what has to be there: `-f|ile`.
  static func shortened(_ text: String) -> Set<String> {
    Set(
      options(text).flatMap { option in
        let parts = option.split(separator: "|")
        let rest = parts.dropFirst().joined()
        return (0...rest.count).map { String(parts[0] + rest.prefix($0)) }
      })
  }
}
