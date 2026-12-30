/// Where a command line begins. A program can also write a title over it for a person to see, and
/// then that is all there is.
extension CommandShape {
  /// What the first word tells.
  struct Start {
    /// The interpreter or package runner, by its family.
    let family: String
    /// What it runs, when a title says so.
    var script: Script?
    /// What is left to read when no title says so.
    let arguments: ArraySlice<String>
    /// Whether these are the words of a title.
    var isTitle = false
  }

  /// Nil when the program is no interpreter.
  func start() -> Start? {
    let arguments = process.arguments.dropFirst()
    if name == "beam.smp" { return Self.elixir(in: arguments) }
    // Of another user's process the title may even be all that is known, in place of the path.
    let isInPlaceOfPath = process.arguments.isEmpty && !process.executablePath.hasPrefix("/")
    let first = isInPlaceOfPath ? process.executablePath : process.arguments.first ?? ""
    // Only a path can have spaces in it and still be one word.
    if first.hasPrefix("/") { return start(at: first, arguments) }

    let words = first.split(separator: " ").map(String.init)
    let called = CommandGrammar.family(of: words.first?.lastComponent ?? "")
    let isCalledInterpreter = CommandGrammar.of(called) != nil
    if isCalledInterpreter, words.count == 1 { return Start(family: called, arguments: arguments) }
    let family = isInPlaceOfPath ? called : CommandGrammar.family(of: name)
    guard CommandGrammar.of(family) != nil else { return nil }
    guard let word = words.first, Self.isAlone(process) || Self.isServer(first) else {
      return Start(family: family, arguments: arguments)
    }
    guard isCalledInterpreter else {
      return Start(
        family: family, script: Self.title(word.lastComponent[...]), arguments: arguments)
    }
    // `node (vitest 3)` tells what it runs, and `npm run dev` is a command line again.
    if words[1].hasPrefix("(") {
      return Start(family: family, script: Self.title(words[1].dropFirst()), arguments: arguments)
    }
    // With two spaces in a row there was a word between them, and an empty one.
    let all = first.drop { $0 == " " }.split(separator: " ", omittingEmptySubsequences: false)
    return Start(family: called, arguments: all.dropFirst().map(String.init)[...], isTitle: true)
  }

  private static func isRunner(_ family: String) -> Bool {
    CommandGrammar.runners[family] != nil || family == "bun"
  }

  func packageRunnerTitle(_ start: Start) -> Start? {
    if start.isTitle, start.script == nil, Self.isRunner(start.family) {
      return Start(family: start.family, arguments: start.arguments)
    }
    return absoluteRunnerTitle(for: start.family)
  }

  /// An installed entry point can name a different runner than its package does.
  /// A local file with the same base name cannot tell us what it runs.
  private func absoluteRunnerTitle(for interpreter: String) -> Start? {
    guard interpreter == "node" || Self.isRunner(interpreter),
      let first = process.arguments.first, first.hasPrefix("/"), first.containsBytes(of: " "),
      first != process.executablePath, Self.isAlone(process)
    else { return nil }
    let words = first.split(separator: " ", omittingEmptySubsequences: false)
    guard let path = words.first.map(String.init), let script = file(path),
      !script.keys.isEmpty, let family = script.runnerFamily, Self.isRunner(family)
    else { return nil }
    if !Self.isNodeWrapper(path) {
      // Native runners and extensionless aliases can also write their own titles.
      // Behind Node, a local bin directory alone is no evidence of an installation.
      let parts = path.split(separator: "/")
      guard !parts.contains(".."), !Self.endsLikeScript(path),
        CommandGrammar.family(of: path.lastComponent) == family,
        interpreter == family
          || (parts.dropLast().last == "bin" && Self.isNodePrefix(parts.dropLast(2)))
      else { return nil }
    }
    return Start(family: family, arguments: words.dropFirst().map(String.init)[...])
  }

  private func start(at path: String, _ arguments: ArraySlice<String>) -> Start? {
    let called = CommandGrammar.family(of: path.lastComponent)
    let isTitle = hasPathTitle
    if CommandGrammar.of(called) != nil, !isTitle {
      return Start(family: called, arguments: arguments)
    }
    let family = CommandGrammar.family(of: name)
    guard CommandGrammar.of(family) != nil else { return nil }
    // Without a title somebody has given the interpreter the path of what it runs for its own.
    if isTitle {
      let program = Self.programPath(inTitleOf: process)
      let words = program.map { Self.words(behind: $0, inTitleOf: process) }
      let node =
        family == "node" && program.map { CommandGrammar.family(of: $0.lastComponent) } == family
      return Start(
        family: family, script: program.flatMap(file), arguments: words ?? [], isTitle: node)
    }
    let isCertain = !path.containsBytes(of: " ")
    return Start(family: family, script: isCertain ? file(path) : nil, arguments: arguments)
  }

  /// Erlang runs Elixir. Its own arguments come first, and behind `-extra` is what Elixir reads.
  /// Nil when nothing says that this is Elixir.
  private static func elixir(in arguments: ArraySlice<String>) -> Start? {
    guard let end = arguments.firstIndex(of: "-extra") else { return nil }
    let own = arguments[(end + 1)...]
    // It is told where Elixir lies, and to start it. Its build tool is known by its file.
    let isElixir = arguments[..<end].contains { $0 == "-elixir_root" || $0 == "elixir" }
    guard isElixir || own.first?.hasSuffix("/mix") == true else { return nil }
    let isShell = own.prefix { $0.hasPrefix("-") || $0.hasPrefix("+") }.contains("+iex")
    return Start(family: isShell ? "iex" : "elixir", arguments: own)
  }

  private static func title(_ text: Substring) -> Script? {
    let word = String(text.prefix { !"(:) ".contains($0) })
    guard isWord(word) else { return nil }
    // `bazel(storefront)` is the server, and `bazel` a command that talks to it.
    return Script(name: word, keys: isServer(text) ? [word + "()", word] : [word])
  }

  /// Whether it is called like `bazel(storefront)`. The server of Bazel is started by that name, so
  /// its arguments are still there.
  private static func isServer(_ text: some StringProtocol) -> Bool {
    text.first { "(:) ".contains($0) } == "("
  }

  /// Whether there is nothing behind the first word. A title is written over the whole command
  /// line, and what it does not need is empty.
  private static func isAlone(_ process: ProcessRecord) -> Bool {
    process.arguments.dropFirst().allSatisfy(\.isEmpty)
  }

  // MARK: The path in a title

  /// Where programs are kept. Hardly any of them has a space in its name there.
  private static let programFolders: Set<String> = [
    "bin", "sbin", "exe", "libexec", "script", "shims", ".bin",
  ]

  /// Whether an interpreter has a title that begins with a path. Bundler writes there what it runs,
  /// `/opt/gems/bin/rspec spec/models`, all of it in one string.
  var hasPathTitle: Bool {
    guard let first = process.arguments.first, first.hasPrefix("/"), first.containsBytes(of: " "),
      first != process.executablePath, Self.isAlone(process)
    else { return false }
    let family = CommandGrammar.family(of: process.name)
    guard CommandGrammar.of(family) != nil else { return false }
    if CommandGrammar.family(of: first.lastComponent) != family { return true }
    // A pattern can end in the interpreter's name. A known runner can establish that
    // this is a Node title, but only the leading path can supply a name.
    guard family == "node", let path = Self.programPath(inTitleOf: process) else { return false }
    if CommandGrammar.family(of: path.lastComponent) == family { return true }
    guard let runner = absoluteRunnerTitle(for: family) else { return false }
    return reading(from: runner, forRules: true).interpreter == family
  }

  /// The path such a title begins with. Everything behind it are arguments, and those can hold
  /// anything. It ends at the first space, but a folder can have a space in its name as well. So it
  /// is nil unless the file lies where programs are kept, or below the folder the process works in.
  static func programPath(inTitleOf process: ProcessRecord) -> String? {
    process.arguments.first.flatMap { programPath(in: $0, of: process) }
  }

  static func programPath(in title: String, of process: ProcessRecord) -> String? {
    let directory = process.workingDirectory.map { $0.hasSuffix("/") ? $0 : $0 + "/" } ?? "/"
    let isBelow = title.hasPrefix(directory) && !ProgramCatalog.isTooWide(Project(root: directory))
    let known = isBelow ? directory : ""
    let words = title.dropFirst(known.count).split(separator: " ", omittingEmptySubsequences: false)
    guard let word = words.first, !word.isEmpty else { return nil }
    let path = known + word
    if isProgramFile(path) { return path }
    let mayGoOn = words.dropFirst().prefix { !$0.hasPrefix("-") }.contains(where: isProgramFile)
    return isBelow && !mayGoOn ? path : nil
  }

  /// What stands behind the path. It only tells whether a word is there, because a value with a
  /// space in it has become several.
  static func words(behind path: String, inTitleOf process: ProcessRecord) -> ArraySlice<String> {
    guard let title = process.arguments.first, title.hasPrefix(path) else { return [] }
    return title.dropFirst(path.count).split(separator: " ").map(String.init)[...]
  }

  /// Whether a file lies right in a folder where programs are kept.
  private static func isProgramFile(_ path: some StringProtocol) -> Bool {
    path.split(separator: "/").dropLast().last.map { programFolders.contains(String($0)) } ?? false
  }
}
