/// The strict reading, for names a person sees. The value of an option, a line of code or an
/// address with a password in it must never be taken for the name of a program, so whatever is
/// not certain gives no name at all.
extension CommandShape {
  /// What an interpreter or a package runner was asked to run.
  struct Script {
    /// As a person knows it: `vite`, `train.py`, `storefront/index.js`, `pnpm dev`.
    let name: String
    /// What the catalogue may know it by, the most telling first. Empty for a file a person
    /// wrote, so that their own `vite.mjs` is not taken for vite.
    var keys: [String]
    /// Where it is written down. Nil when the command line does not say.
    var path: String?
    /// Keep this even when a namesake loses its catalogue keys. A title or wrapper that
    /// names only a runner does not identify the program listening behind it.
    let runnerFamily: String?

    init(name: String, keys: [String] = [], path: String? = nil, base: String? = nil) {
      self.name = name
      self.keys = keys
      self.path = path
      // A file like npm-cli.js may be a runner even outside a known installation.
      let candidates = keys.isEmpty ? base.map { [$0] } ?? [] : keys
      runnerFamily = candidates.lazy.map(CommandGrammar.family).first {
        CommandGrammar.of($0) != nil
      }
    }
  }

  /// What the command establishes, without keeping any of its words.
  enum Resolution: Sendable {
    case executable
    case script(hasKeys: Bool)
    case inlineCode
    case unresolved
  }

  struct Reading {
    /// The innermost interpreter or package runner, by its family: `python` for
    /// `uv run python3.14 train.py`.
    var interpreter: String?
    var script: Script?
    var stoppedAtArgumentFile = false
    fileprivate var runsInlineCode = false
    fileprivate(set) var nodeWatches = false

    /// Only arguments passed to a script or inline code describe its job. In test mode
    /// even the positional arguments are patterns, and there is no single script.
    func nodeArgumentsMatch(_ matches: (String) -> Bool) -> Bool {
      if runsInlineCode, options.last?.contains("=") == false {
        return arguments.dropFirst().contains(where: matches)
      }
      guard (script != nil && script?.runnerFamily == nil) || runsInlineCode else { return false }
      return arguments.contains(where: matches)
    }

    var resolution: Resolution {
      guard interpreter != nil else { return .executable }
      if let script {
        guard script.runnerFamily == nil else { return .unresolved }
        return .script(hasKeys: !script.keys.isEmpty)
      }
      return runsInlineCode ? .inlineCode : .unresolved
    }
    /// The arguments of the program itself.
    fileprivate var arguments: ArraySlice<String>
    /// What stands before it: the options of whatever runs it.
    fileprivate var options: ArraySlice<String> = []

    /// The command given to the program, `build` in `docker --context example build .`, when it
    /// is one of `known`. Words in `passed` may stand before it, as in `surreal db start`.
    func command(among known: Set<String>, passing passed: Set<String> = ["db"]) -> String? {
      var mayBeValue = false
      for word in arguments {
        if known.contains(word) { return word }
        // A word right after an option may be its value.
        guard word.hasPrefix("-") || passed.contains(word) || mayBeValue else { return nil }
        mayBeValue = word.hasPrefix("-") && !word.contains("=")
      }
      return nil
    }

    /// Whether there is an option that begins like this. Java is told a lot about a program before
    /// it is named, so those options count as well.
    func hasArgument(startingWith start: String) -> Bool {
      arguments.contains { $0.hasPrefix(start) } || options.contains { $0.hasPrefix(start) }
    }
  }

  var reading: Reading { reading(forRules: false) }

  /// A title has lost the boundaries of values containing spaces. Use Node's grammar to
  /// delimit argument matches, but never promote that reading to a name or listener identity.
  func reading(forRules: Bool) -> Reading {
    if forRules, let nestedNode { return nestedNode }
    if let source = process.openCodeSource {
      return Reading(
        interpreter: "bun", script: Script(name: "opencode", keys: ["opencode"]),
        arguments: source.dropFirst())
    }
    guard let start = start() else { return Reading(arguments: process.arguments.dropFirst()) }
    return reading(from: start, forRules: forRules)
  }

  func reading(from start: Start, forRules: Bool) -> Reading {
    var reading = Reading(arguments: start.arguments)
    if let script = start.script, !(forRules && start.isTitle) {
      reading.interpreter = start.family
      reading.script = script
      // An absolute title may name only Java. Check the boundary without using the
      // remaining words of the title to identify a class or a package.
      if script.runnerFamily == start.family, !script.keys.isEmpty,
        let grammar = CommandGrammar.of(start.family), grammar.readsArgumentFiles,
        start.arguments.contains(where: Self.hasArgumentFileMarker), Self.hasPathTitle(process)
      {
        var search = Search(
          for: self, in: start.arguments, ofTitle: true, by: grammar, of: start.family)
        if search.script() == nil || search.stoppedAtArgumentFile {
          reading.stoppedAtArgumentFile = true
          reading.arguments = []
        }
      }
      return reading
    }
    var family = start.family
    // A runner can run an interpreter, and an interpreter a runner that is a script itself.
    for _ in 0..<4 {
      reading.interpreter = family
      guard let grammar = CommandGrammar.of(family) else { break }
      let strictTitle = start.isTitle && !(forRules && family == "node")
      var search = Search(
        for: self, in: reading.arguments, ofTitle: strictTitle, by: grammar, of: family)
      let script = search.script()
      if search.nodeWatches { reading.nodeWatches = true }
      // The search can stop before Java reaches a file that supplies the main class.
      if search.stoppedAtArgumentFile
        || (script == nil && grammar.readsArgumentFiles
          && search.arguments.contains(where: Self.hasArgumentFileMarker))
      {
        reading.stoppedAtArgumentFile = true
        reading.arguments = []
        return reading
      }
      reading.arguments = search.arguments
      guard var script else {
        reading.runsInlineCode = search.runsInlineCode
        break
      }
      let next = script.runnerFamily
      guard let next, !script.keys.isEmpty, search.runsCommand else {
        // A file named `node` is neither another interpreter nor its catalogue entry.
        if next != nil { script.keys = [] }
        let isKnownByTask = !grammar.taskScripts.isDisjoint(with: script.keys)
        reading.script =
          isKnownByTask ? Self.script(script.name, for: reading.arguments.first) : script
        break
      }
      family = next
    }
    reading.options = start.arguments.prefix(upTo: reading.arguments.startIndex)
    return reading
  }

  /// Node runs these installed entry points on behalf of a package manager or TypeScript.
  /// The same name in a project's scripts tells us nothing about its arguments.
  static func isNodeWrapper(_ path: String) -> Bool {
    guard
      path.containsBytes(of: "bin/") || path.containsBytes(of: "dist/")
        || path.containsBytes(of: ".yarn/releases/") || path.containsBytes(of: "libexec/")
    else { return false }
    let parts = path.split(separator: "/")
    // A parent reference may cross a symbolic link. Neither spelling proves an installation.
    guard let file = parts.last, !parts.contains(".."), !path.hasSuffix("/") else { return false }
    let folder = parts.dropLast().last
    if ["npm", "npx", "pnpm", "pnpx", "yarn", "yarnpkg", "tsx", "ts-node"].contains(file) {
      if folder == ".bin" { return parts.dropLast(2).last == "node_modules" }
      guard folder == "bin", path.hasPrefix("/") else { return false }
      return isNodePrefix(parts.dropLast(2))
    }
    if folder == "releases", parts.dropLast(2).last == ".yarn", file.hasPrefix("yarn-") {
      return file.hasSuffix(".cjs") || file.hasSuffix(".js")
    }
    if file == "yarn.js", parts.suffix(3) == ["libexec", "bin", "yarn.js"],
      path.hasPrefix("/"), let version = parts.dropLast(3).last, isVersion(version),
      parts.dropLast(4) == ["opt", "homebrew", "Cellar", "yarn"]
        || parts.dropLast(4) == ["usr", "local", "Cellar", "yarn"]
    {
      return true
    }
    guard let index = parts.lastIndex(of: "node_modules") else { return false }
    switch parts[(index + 1)...].joined(separator: "/") {
    case "npm/bin/npm-cli.js", "npm/bin/npx-cli.js", "pnpm/bin/pnpm.cjs", "pnpm/bin/pnpx.cjs",
      "yarn/bin/yarn.js", "tsx/dist/cli.mjs", "ts-node/dist/bin.js", "corepack/dist/npm.js",
      "corepack/dist/pnpm.js", "corepack/dist/yarn.js":
      return true
    default: return false
    }
  }

  static func isNodePrefix(_ prefix: ArraySlice<Substring>) -> Bool {
    if prefix == ["usr"] || prefix == ["usr", "local"] || prefix == ["opt"]
      || prefix == ["opt", "homebrew"] || prefix == ["opt", "local"]
    {
      return true
    }
    guard prefix.first == "Users", prefix.count >= 3 else { return false }
    let manager = prefix.dropFirst(2)
    if manager == [".volta"] { return true }
    guard let version = manager.last, isVersion(version) else { return false }
    return manager.dropLast() == [".nvm", "versions", "node"]
      || manager.dropLast() == [".asdf", "installs", "nodejs"]
  }

  /// `mix phx.server`. The task may come with any package, so where the script lies says nothing.
  private static func script(_ name: String, for task: String?) -> Script {
    guard let task, isTask(task) else { return Script(name: name) }
    return Script(name: name + " " + task)
  }

  // MARK: Naming it

  private static let extensions = [
    ".mjs", ".cjs", ".mts", ".cts", ".js", ".jsx", ".ts", ".tsx", ".py", ".sh", ".zsh", ".bash",
    ".fish", ".rb", ".pl", ".php", ".java", ".jar", ".dll", ".lua", ".R", ".r", ".jl", ".ps1",
    ".dart", ".ex", ".exs", ".scpt", ".applescript", ".snapshot",
  ]
  /// They say nothing by themselves, so the folder of the package is told with them.
  private static let genericNames: Set<String> = [
    "index", "main", "server", "cli", "start", "run", "__main__",
  ]
  /// Folders that say nothing about what is in them. In `unknown` lies a plugin without a version.
  private static let genericFolders: Set<Substring> = [
    "dist", "build", "bin", "lib", "libexec", "src", "out", "esm", "cjs", "scripts", "unknown",
  ]
  private static let packageFolders: Set<Substring> = [
    "node_modules", "site-packages", "dist-packages",
  ]

  func file(_ word: String) -> Script? {
    file(word, afterOptions: false)
  }

  func file(_ word: String, afterOptions: Bool) -> Script? {
    guard !word.isEmpty, Self.mayBeFile(word, afterOptions: afterOptions) else { return nil }
    let path = path(to: word)
    var folders = Self.parts(of: path ?? word)
    guard let file = folders.popLast().map({ String($0).withoutPackaging }), Self.isName(file)
    else { return nil }
    // `node .` runs whatever the folder holds.
    if word.hasSuffix("/") || word.split(separator: "/").last?.allSatisfy({ $0 == "." }) == true {
      return Script(name: file, path: path)
    }

    let ending = Self.extensions.first(where: file.hasSuffix)
    let base = String(file.dropLast(ending?.count ?? 0))
    let package = Self.package(in: folders)
    var keys: [String] = []
    if let package {
      let inner = package.folders.filter { !Self.genericFolders.contains($0) }.map(String.init)
      keys = [([package.name] + inner + [base]).joined(separator: "/"), package.name]
    } else if ending == ".jar" {
      keys = [base, ProgramCatalog.withoutVersion(base), Self.withoutStamp(base)]
    } else if [nil, ".dll", ".snapshot"].contains(ending) || Self.isInstalled(folders) {
      keys = [base]
    }
    let telling = folders.last { !Self.genericFolders.contains($0) && !Self.isVersion($0) }
    let owner = package?.name ?? telling.map(String.init)
    guard Self.genericNames.contains(base.lowercased()), let owner, Self.isName(owner) else {
      return Script(name: file, keys: keys, path: path, base: base)
    }
    return Script(name: owner + "/" + file, keys: keys, path: path, base: base)
  }

  func path(to file: String) -> String? {
    Self.path(to: file, in: process.workingDirectory)
  }

  /// The whole path of a file on the command line. Nil when it depends on a folder nobody knows.
  static func path(to file: String, in directory: String?) -> String? {
    if file.hasPrefix("/") { return "/" + parts(of: file).joined(separator: "/") }
    return directory.map { "/" + parts(of: $0 + "/" + file).joined(separator: "/") }
  }

  private static func parts(of path: String) -> [Substring] {
    var parts: [Substring] = []
    for part in path.split(separator: "/") where part != "." {
      if part == ".." { _ = parts.popLast() } else { parts.append(part) }
    }
    return parts
  }

  /// The package a file came with, and the folders between the two.
  private static func package(
    in folders: [Substring]
  ) -> (name: String, folders: ArraySlice<Substring>)? {
    guard let start = folders.lastIndex(where: packageFolders.contains) else { return nil }
    let rest = folders[(start + 1)...]
    // Links to the programs of all packages.
    guard let first = rest.first, first != ".bin" else { return nil }
    let count = first.hasPrefix("@") ? 2 : 1
    return (rest.prefix(count).joined(separator: "/"), rest.dropFirst(count))
  }

  /// Whether a file came with a package, and nobody wrote or built it where it lies.
  static func isInstalled(_ path: String) -> Bool { isInstalled(path.split(separator: "/")) }

  private static func isInstalled(_ folders: [Substring]) -> Bool {
    folders.contains(where: holdsPackages)
  }

  private static func holdsPackages(_ folder: Substring) -> Bool {
    packageFolders.contains(folder) || [".venv", "venv", ".yarn", "Cellar"].contains(folder)
  }

  /// What a path tells about a file. When it came with a package that begins behind the last folder
  /// packages are installed into: whatever lies before is called after a project or a person.
  static func tellingPart(of path: String) -> String {
    let folders = path.split(separator: "/").dropLast()
    guard let last = folders.last(where: holdsPackages) else { return path }
    return String(path[last.endIndex...])
  }

  /// Whether a folder is only called after a version, `1.0.0` or `v2.1.0-beta`, or after a commit
  /// or a digest. Whoever keeps every version in a folder of its own does it like that.
  private static func isVersion(_ folder: Substring) -> Bool {
    let version = folder.hasPrefix("v") ? folder.dropFirst() : folder
    let number = version.prefix { $0.isNumber || $0 == "." }
    let rest = version[number.endIndex...]
    if number.first?.isNumber == true {
      if rest.isEmpty || number.contains(".") && "-+".contains(rest.prefix(1)) { return true }
    }
    return folder.count >= 12 && folder.contains(where: \.isNumber)
      && folder.allSatisfy { "0123456789abcdef-".contains($0) }
  }

  /// The name of a file that is made anew each time, without its number:
  /// `example-20260101120000000_3`.
  private static func withoutStamp(_ name: String) -> String {
    let stamp = name.reversed().prefix { $0.isNumber || $0 == "-" || $0 == "_" }
    return stamp.filter(\.isNumber).count < 8 ? name : String(name.dropLast(stamp.count))
  }

  /// `example-tool@2` and `example-tool==1.2` without the version.
  static func package(_ word: String) -> Script? {
    let scope = word.hasPrefix("@") ? "@" : ""
    let name = scope + word.dropFirst(scope.count).prefix { !"@=<>!~[;".contains($0) }
    // Anything else with a slash in it is an address, and `git@example.com:tool` is one too.
    guard name.filter({ $0 == "/" }).count == scope.count, isWord(name), !isAddress(word) else {
      return nil
    }
    return Script(name: name, keys: [name])
  }

  /// `@std/http@1.0.0/file-server`, a program in a package, without the version.
  static func package(at address: Substring) -> Script? {
    var parts = address.split(separator: "/")
    let count = address.drop { $0 == "/" }.hasPrefix("@") ? 2 : 1
    guard parts.count >= count else { return nil }
    parts[count - 1] = parts[count - 1].prefix { $0 != "@" }
    let package = parts.prefix(count).joined(separator: "/")
    let name = parts.joined(separator: "/")
    // One more of these, and it is an address after all.
    guard isWord(name), !name.contains(":"), !name.dropFirst().contains("@") else { return nil }
    return Script(name: name, keys: [name, package])
  }

  static func module(_ name: String) -> Script? {
    // Java names the module as well: `org.example.app/org.example.app.Main`.
    if let slash = name.lastIndex(of: "/") { return type(String(name[slash...].dropFirst())) }
    return isWord(name) ? Script(name: name, keys: [name]) : nil
  }

  static func type(_ name: String) -> Script? {
    let parts = name.split(separator: ".").map(String.init)
    guard isWord(name), let last = parts.last else { return nil }
    let isGeneric = genericNames.contains(
      (last.hasSuffix("Kt") ? String(last.dropLast(2)) : last).lowercased())
    return Script(
      name: isGeneric ? parts.suffix(2).joined(separator: ".") : last,
      keys: [name, last, parts.prefix(2).joined(separator: ".")])
  }

  // MARK: What may be a name

  /// Whether a word can be the path of a file. One with a space in it may be code just as well,
  /// so there has to be more to it.
  private static func mayBeFile(_ word: String, afterOptions: Bool = false) -> Bool {
    guard afterOptions || !word.hasPrefix("-"), !isAddress(word), !isVariable(word),
      !word.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
    else { return false }
    return !word.contains(where: \.isWhitespace) || isPath(word)
      || extensions.contains(where: word.hasSuffix)
  }

  static func looksLikeFile(_ word: String) -> Bool {
    mayBeFile(word) && !word.hasPrefix("@")
      && (isPath(word) || extensions.contains(where: word.hasSuffix) || word.contains("/"))
  }

  private static func isPath(_ word: String) -> Bool {
    word.hasPrefix("/") || word.hasPrefix("./") || word.hasPrefix("../")
  }

  /// Whether a word is hardly anything else than a file somebody has written code in.
  static func endsLikeScript(_ word: String) -> Bool {
    extensions.contains(where: word.hasSuffix) && !word.contains(where: \.isWhitespace)
      && mayBeFile(word)
  }

  /// `https://…`, `data:…`, `me:abc@example.com/…`, `//example.com/…`, `tool.js?key=abc`. A file
  /// can be called like that as well, but nobody can tell the two apart.
  private static func isAddress(_ word: String) -> Bool {
    word.prefix { $0 != "/" }.contains(":") || word.hasPrefix("//") || word.contains("?")
      || word.containsBytes(of: "://")
  }

  /// `TOKEN=abc`, which belongs to the environment.
  private static func isVariable(_ word: String) -> Bool {
    let name = word.prefix { $0 != "=" }
    return name.count < word.count && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
  }

  /// Whether a file or a folder can be shown by this name: not too long, and nothing in it that
  /// would change the text around it.
  private static func isName(_ text: String) -> Bool {
    (1...100).contains(text.count)
      && text.unicodeScalars.allSatisfy {
        switch $0.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: false
        default: true
        }
      }
  }

  /// Whether a word can be the name of something a runner has to do.
  static func isTask(_ word: String) -> Bool {
    isWord(word) && !word.contains("@") && !word.containsBytes(of: "//")
  }

  /// Whether a word can be the name of a package, a class or a script of a package.
  static func isWord(_ text: String) -> Bool {
    (1...100).contains(text.utf8.count) && !text.hasPrefix("-")
      && text.utf8.allSatisfy {
        switch $0 {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
          UInt8(ascii: "0")...UInt8(ascii: "9"):
          true
        default: "._-@/:+$".utf8.contains($0)
        }
      }
  }
}
