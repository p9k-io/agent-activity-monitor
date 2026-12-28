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
    /// It names the file to run, `java -jar`.
    case file
    /// It names a module to run, `python -m`, in the same word or in the next one.
    case module(String?)
    /// What follows is code, or the program comes from somewhere else.
    case code
    case unknown
  }

  var expects: Expected
  /// Words that may stand before the program, and what comes after them: `npm exec`, `bun run`.
  var verbs: [String: Expected] = [:]
  /// Those among them that nobody writes when they talk about it: `pnpm run dev` is `pnpm dev`.
  var silentVerbs: Set<String> = []
  var packageScripts = PackageScripts.none

  /// Single letters that take the rest of their word as a value, or else the next word. Letters
  /// can be joined behind one dash, `python -um tool`.
  var valueLetters = ""
  /// Single letters that take only the rest of their word.
  var attachedLetters = ""
  var moduleLetters = ""
  var codeLetters = ""
  /// Whether a single dash starts a whole word, as in `java -jar`, and not letters.
  var hasLongSingleDash = false

  var valueOptions: Set<String> = []
  var fileOptions: Set<String> = []
  var moduleOptions: Set<String> = []
  var codeOptions: Set<String> = []
  var switches: Set<String> = []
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

  func role(of word: String) -> Role {
    let option = String(word.prefix { $0 != "=" })
    let value = option.count < word.count ? String(word.dropFirst(option.count + 1)) : nil
    if codeOptions.contains(option) { return .code }
    if fileOptions.contains(option) { return .file }
    if moduleOptions.contains(option) { return .module(value) }
    if valueOptions.contains(option) { return value == nil ? .value : .alone }
    if !hasLongSingleDash, !word.hasPrefix("--") { return role(ofLetters: word.dropFirst()) }
    return value != nil || listsAllValues || switches.contains(option) ? .alone : .unknown
  }

  private func role(ofLetters letters: Substring) -> Role {
    var rest = letters
    while let letter = rest.popFirst() {
      if codeLetters.contains(letter) { return .code }
      if moduleLetters.contains(letter) { return .module(rest.isEmpty ? nil : String(rest)) }
      if valueLetters.contains(letter) { return rest.isEmpty ? .value : .alone }
      if attachedLetters.contains(letter) { return .alone }
    }
    return .alone
  }
}

extension CommandGrammar {
  /// The interpreter or runner behind a name: `python3.14`, `Python` and `python` are one, and so
  /// are `-zsh`, which is how a login shell is called, and `zsh`.
  static func family(of name: String) -> String {
    let name = name.withoutExe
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

  static func of(_ family: String) -> CommandGrammar? { all[family] }

  /// Runners by the files their packages start them with.
  private static let aliases = [
    "nodejs": "node", "npm-cli": "npm", "npx-cli": "npx", "npm/npx-cli": "npx",
    "corepack/npm": "npm", "corepack/pnpm": "pnpm", "corepack/yarn": "yarn", "yarnpkg": "yarn",
  ]

  private static let all: [String: CommandGrammar] = [
    "node": node, "bun": bun, "deno": deno, "tsx": tsx, "ts-node": tsNode,
    "python": python, "ruby": ruby, "perl": perl, "php": php,
    "sh": shell, "bash": shell, "zsh": shell, "dash": shell, "ksh": shell, "fish": fish,
    "java": java, "dotnet": dotnet,
    "npm": npm, "npx": npx, "pnpx": npx, "pnpm": pnpm, "yarn": yarn, "bunx": bunx,
    "uv": uv, "uvx": uvx,
  ]

  // MARK: Interpreters

  private static let nodeValues: Set<String> = [
    "--require", "--import", "--loader", "--experimental-loader", "--conditions", "--env-file",
    "--env-file-if-exists", "--input-type", "--inspect-port", "--title", "--watch-path",
    "--cpu-prof-dir", "--heap-prof-dir", "--diagnostic-dir", "--report-dir",
    "--redirect-warnings", "--openssl-config", "--snapshot-blob", "--test-global-setup",
    "--test-reporter", "--test-reporter-destination", "--trace-event-file-pattern",
  ]

  private static let node = CommandGrammar(
    expects: .file, valueLetters: "rC", codeLetters: "ep", valueOptions: nodeValues,
    codeOptions: ["--eval", "--print", "--run"])

  private static let tsx = CommandGrammar(
    expects: .file, verbs: ["watch": .file], valueLetters: "rC", codeLetters: "ep",
    valueOptions: nodeValues.union(["--tsconfig"]), codeOptions: ["--eval", "--print"])

  private static let tsNode = CommandGrammar(
    expects: .file, valueLetters: "rPOCDI", codeLetters: "ep",
    valueOptions: [
      "--project", "--require", "--compiler", "--compiler-options", "--ignore", "--cwd",
      "--ignore-diagnostics", "--scope-dir",
    ], codeOptions: ["--eval", "--print"])

  private static let bun = CommandGrammar(
    expects: .fileOrTask, verbs: ["run": .fileOrTask, "x": .package],
    packageScripts: .allBut(packageCommands.union(["build", "test"])), valueLetters: "rcFdlu",
    codeLetters: "ep",
    valueOptions: [
      "--preload", "--config", "--cwd", "--env-file", "--port", "--filter", "--conditions",
      "--tsconfig-override", "--define", "--loader", "--shell",
    ], codeOptions: ["--eval", "--print"],
    switches: ["--watch", "--hot", "--bun", "--smol", "--silent", "--no-clear-screen"])

  private static let deno = CommandGrammar(
    expects: .fileOrTask,
    verbs: [
      "run": .file, "serve": .file, "test": .file, "bench": .file, "task": .task, "eval": .code,
      "repl": .code,
    ], valueLetters: "cL",
    valueOptions: [
      "--config", "--import-map", "--cert", "--location", "--lock", "--seed", "--ext", "--host",
      "--port", "--log-level",
    ])

  private static let python = CommandGrammar(
    expects: .file, valueLetters: "WX", moduleLetters: "m", codeLetters: "c",
    valueOptions: ["--check-hash-based-pycs"])

  private static let ruby = CommandGrammar(
    expects: .file, valueLetters: "IrECF", attachedLetters: "KWTx0", codeLetters: "e",
    valueOptions: ["--encoding", "--external-encoding", "--internal-encoding"])

  private static let perl = CommandGrammar(
    expects: .file, valueLetters: "I", attachedLetters: "MmiFCxdD0lV", codeLetters: "eE")

  private static let php = CommandGrammar(
    expects: .file, valueLetters: "cdtSz", codeLetters: "rRBE",
    valueOptions: ["--php-ini", "--define", "--docroot", "--server", "--zend-extension"],
    codeOptions: ["--run", "--process-code", "--process-begin", "--process-end"])

  /// `-s` reads the script from somewhere else, so no word after it names one.
  private static let shell = CommandGrammar(
    expects: .file, valueLetters: "oO", codeLetters: "cs",
    valueOptions: ["--rcfile", "--init-file"],
    switches: ["--login", "--posix", "--norc", "--noprofile", "--no-rcs", "--verbose"])

  private static let fish = CommandGrammar(
    expects: .file, valueLetters: "Cdofp", codeLetters: "c",
    valueOptions: ["--init-command", "--debug", "--debug-output", "--features", "--profile"],
    codeOptions: ["--command"], switches: ["--login", "--interactive", "--no-config", "--private"])

  private static let java = CommandGrammar(
    expects: .type, hasLongSingleDash: true,
    valueOptions: [
      "-cp", "-classpath", "--class-path", "-p", "--module-path", "--upgrade-module-path",
      "--add-modules", "--limit-modules", "--add-exports", "--add-opens", "--add-reads",
      "--patch-module", "--enable-native-access", "--source",
    ],
    fileOptions: ["-jar"], moduleOptions: ["-m", "--module"], listsAllValues: true)

  private static let dotnet = CommandGrammar(
    expects: .fileOrTask, verbs: ["exec": .file],
    valueOptions: [
      "--depsfile", "--runtimeconfig", "--additional-deps", "--additionalprobingpath",
      "--fx-version", "--roll-forward",
    ])

  // MARK: Package runners

  /// What the package managers do themselves, as far as they share it.
  private static let packageCommands: Set<String> = [
    "a", "add", "audit", "bin", "cache", "ci", "config", "create", "dedupe", "deploy", "fetch",
    "i", "import", "info", "init", "install", "licenses", "link", "list", "login", "logout", "ls",
    "npm", "outdated", "pack", "patch", "plugin", "pm", "prune", "publish", "rebuild", "remove",
    "rm", "root", "set", "store", "uninstall", "unlink", "unplug", "up", "update", "upgrade",
    "upgrade-interactive", "version", "versions", "why", "workspaces",
  ]

  private static let npm = CommandGrammar(
    expects: .task,
    verbs: ["exec": .package, "x": .package, "run": .task, "run-script": .task],
    packageScripts: .only(["restart", "start", "stop", "t", "test"]),
    valueLetters: "wpC", codeLetters: "c",
    valueOptions: [
      "--prefix", "--workspace", "--package", "--registry", "--userconfig", "--loglevel",
      "--cache", "--script-shell",
    ], codeOptions: ["--call"],
    switches: [
      "--yes", "--no", "--silent", "--quiet", "--if-present", "--workspaces", "--global",
      "--include-workspace-root", "--ignore-scripts", "--offline", "--prefer-offline",
    ])

  private static let npx = CommandGrammar(
    expects: .package, valueLetters: "pwC", codeLetters: "c",
    valueOptions: ["--package", "--workspace", "--prefix", "--registry", "--cache"],
    codeOptions: ["--call"],
    switches: [
      "--yes", "--no", "--no-install", "--quiet", "--silent", "--offline", "--prefer-offline",
    ])

  private static let pnpm = CommandGrammar(
    expects: .task,
    verbs: ["exec": .package, "dlx": .package, "run": .task, "run-script": .task],
    silentVerbs: ["run", "run-script"], packageScripts: .allBut(packageCommands),
    valueLetters: "CF", codeLetters: "c",
    valueOptions: [
      "--filter", "--filter-prod", "--dir", "--reporter", "--loglevel", "--package",
      "--workspace-concurrency", "--store-dir",
    ],
    switches: [
      "--recursive", "--workspace-root", "--parallel", "--stream", "--aggregate-output",
      "--silent", "--if-present", "--no-bail", "--bail", "--sequential", "--offline",
      "--prefer-offline", "--frozen-lockfile", "--ignore-scripts",
    ])

  private static let yarn = CommandGrammar(
    expects: .task,
    verbs: ["exec": .package, "dlx": .package, "run": .task, "workspace": .nothing],
    silentVerbs: ["run", "workspace"], packageScripts: .allBut(packageCommands),
    valueLetters: "p",
    valueOptions: ["--cwd", "--package", "--cache-folder", "--registry"],
    switches: ["--silent", "--quiet", "--offline", "--frozen-lockfile", "--top-level"])

  private static let bunx = CommandGrammar(
    expects: .package, valueLetters: "p", valueOptions: ["--package"],
    switches: ["--bun", "--silent", "--verbose", "--no-install"])

  private static let uvValues: Set<String> = [
    "--with", "--with-editable", "--with-requirements", "--from", "--extra", "--group",
    "--only-group", "--no-group", "--python", "--package", "--project", "--directory",
    "--env-file", "--index", "--default-index", "--index-url", "--extra-index-url",
    "--find-links", "--cache-dir", "--config-file", "--color", "--link-mode", "--resolution",
    "--prerelease", "--constraints", "--overrides", "--python-preference",
  ]
  private static let uvSwitches: Set<String> = [
    "--no-sync", "--frozen", "--locked", "--isolated", "--active", "--no-project", "--exact",
    "--all-extras", "--all-groups", "--dev", "--no-dev", "--script", "--quiet", "--verbose",
    "--offline", "--no-cache", "--refresh", "--upgrade", "--reinstall", "--no-progress",
    "--native-tls", "--managed-python", "--no-managed-python", "--no-config", "--no-env-file",
  ]

  private static let uv = CommandGrammar(
    expects: .task, verbs: ["run": .package, "tool": .task, "uvx": .package],
    valueLetters: "pifw", moduleLetters: "m", valueOptions: uvValues, moduleOptions: ["--module"],
    switches: uvSwitches)

  private static let uvx = CommandGrammar(
    expects: .package, valueLetters: "pifwc", valueOptions: uvValues, switches: uvSwitches)
}
