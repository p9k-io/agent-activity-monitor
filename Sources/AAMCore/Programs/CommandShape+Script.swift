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
    var keys: [String] = []
    /// Where it is written down. Nil when the command line does not say.
    var path: String?
  }

  struct Reading {
    /// The innermost interpreter or package runner, by its family: `python` for
    /// `uv run python3.14 train.py`.
    var interpreter: String?
    var script: Script?
    /// The arguments of the program itself.
    fileprivate var arguments: ArraySlice<String>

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

    func hasArgument(startingWith start: String) -> Bool {
      arguments.contains { $0.hasPrefix(start) }
    }
  }

  var reading: Reading {
    var reading = Reading(arguments: process.arguments.dropFirst())
    guard let (first, title) = start(&reading) else { return reading }
    if let title {
      reading.interpreter = first
      reading.script = title
      return reading
    }
    var family = first
    // A runner can run an interpreter, and an interpreter a runner that is a script itself.
    for _ in 0..<4 {
      reading.interpreter = family
      guard let grammar = CommandGrammar.of(family),
        let script = findScript(in: &reading.arguments, by: grammar, of: family)
      else { break }
      let next = script.keys.lazy.map(CommandGrammar.family).first { CommandGrammar.of($0) != nil }
      guard let next else {
        reading.script = script
        break
      }
      family = next
    }
    return reading
  }

  /// The interpreter the command line begins with. Nil when the program is none. A program can
  /// also write a title over its command line, and then that is all there is.
  private func start(_ reading: inout Reading) -> (family: String, title: Script?)? {
    // Of another user's process the title may even be all that is known, in place of the path.
    let isTitle = process.arguments.isEmpty && !process.executablePath.hasPrefix("/")
    let first = isTitle ? process.executablePath : process.arguments.first ?? ""
    // Only a path can have spaces in it and still be one word.
    let words = first.hasPrefix("/") ? [first] : first.split(separator: " ").map(String.init)
    let called = CommandGrammar.family(of: words.first?.lastComponent ?? "")
    let isCalledInterpreter = CommandGrammar.of(called) != nil
    if isCalledInterpreter, words.count == 1 { return (called, nil) }

    let family = isTitle ? called : CommandGrammar.family(of: name)
    guard CommandGrammar.of(family) != nil else { return nil }
    guard let word = words.first else { return (family, nil) }
    guard isCalledInterpreter else { return (family, Self.title(word.lastComponent[...])) }
    // `node (vitest 3)` tells what it runs, and `npm run dev` is a command line again.
    if words[1].hasPrefix("(") { return (family, Self.title(words[1].dropFirst())) }
    reading.arguments = words.dropFirst()
    return (called, nil)
  }

  private static func title(_ text: Substring) -> Script? {
    let word = String(text.prefix { !"(:) ".contains($0) })
    guard isWord(word) else { return nil }
    // `bazel(storefront)` is the server, and `bazel` a command that talks to it.
    let isCalled = text.dropFirst(word.count).first == "("
    return Script(name: word, keys: isCalled ? [word + "()", word] : [word])
  }

  // MARK: Finding the script

  /// Takes the script and everything before it off `arguments`.
  private func findScript(
    in arguments: inout ArraySlice<String>, by grammar: CommandGrammar, of family: String
  ) -> Script? {
    var expected = grammar.expects
    var said = [family]
    var hasVerb = false
    // Whether the next word may be the value of an option the grammar does not know.
    var isInDoubt = false
    while let word = arguments.popFirst() {
      if word == "--" { continue }
      if word == "-" || word.isEmpty { return nil }
      if word.hasPrefix("-") || word.hasPrefix("+") {
        switch grammar.role(of: word) {
        case .alone: break
        case .value: _ = arguments.popFirst()
        case .file: return arguments.popFirst().flatMap(file)
        case .module(let name): return (name ?? arguments.popFirst()).flatMap(Self.module)
        case .code: return nil
        case .unknown: isInDoubt = true
        }
        continue
      }
      if let next = grammar.verbs[word] {
        if next == .code { return nil }
        if !grammar.silentVerbs.contains(word) { said.append(word) }
        if next == .nothing {
          _ = arguments.popFirst()
        } else {
          expected = next
          hasVerb = true
        }
        continue
      }
      if expected != .task, Self.looksLikeFile(word) { return file(word) }
      switch expected {
      case .file:
        if !isInDoubt { return file(word) }
      case .type: return Self.type(word)
      case .package: return isInDoubt ? nil : Self.package(word)
      case .task, .fileOrTask:
        guard !isInDoubt, Self.isWord(word) else { return nil }
        let isFromPackage = grammar.isPackageScript(word, afterVerb: hasVerb)
        return Script(
          name: (said + [word]).joined(separator: " "),
          path: isFromPackage ? path(to: "package.json") : nil)
      case .nothing, .code: return nil
      }
    }
    return nil
  }

  // MARK: Naming it

  private static let extensions = [
    ".mjs", ".cjs", ".mts", ".cts", ".js", ".jsx", ".ts", ".tsx", ".py", ".sh", ".zsh", ".bash",
    ".fish", ".rb", ".pl", ".php", ".java", ".jar", ".dll",
  ]
  /// They say nothing by themselves, so the folder of the package is told with them.
  private static let genericNames: Set<String> = [
    "index", "main", "server", "cli", "start", "run", "__main__",
  ]
  /// Folders that say nothing about what is in them.
  private static let genericFolders: Set<Substring> = [
    "dist", "build", "bin", "lib", "src", "out", "esm", "cjs", "scripts",
  ]
  private static let packageFolders: Set<Substring> = [
    "node_modules", "site-packages", "dist-packages",
  ]

  private func file(_ word: String) -> Script? {
    guard !word.contains("://") else { return nil }
    let path = path(to: word)
    var folders = Self.parts(of: path ?? word)
    guard let file = folders.popLast().map(String.init), Self.isName(file) else { return nil }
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
      keys = [base, ProgramCatalog.withoutVersion(base)]
    } else if ending == nil || ending == ".dll" || Self.isInstalled(folders) {
      keys = [base]
    }
    let owner = package?.name ?? folders.last { !Self.genericFolders.contains($0) }.map(String.init)
    guard Self.genericNames.contains(base.lowercased()), let owner, Self.isName(owner) else {
      return Script(name: file, keys: keys, path: path)
    }
    return Script(name: owner + "/" + file, keys: keys, path: path)
  }

  private func path(to file: String) -> String? {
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
    folders.contains {
      packageFolders.contains($0) || $0 == ".venv" || $0 == "venv" || $0 == ".yarn"
    }
  }

  /// `example-tool@2` and `example-tool==1.2` without the version.
  private static func package(_ word: String) -> Script? {
    let scope = word.hasPrefix("@") ? "@" : ""
    let name = scope + word.dropFirst(scope.count).prefix { !"@=<>!~[;".contains($0) }
    // Anything else with a slash in it is an address.
    guard name.filter({ $0 == "/" }).count == scope.count, isWord(name), !name.contains(":") else {
      return nil
    }
    return Script(name: name, keys: [name])
  }

  private static func module(_ name: String) -> Script? {
    // Java names the module as well: `org.example.app/org.example.app.Main`.
    if let slash = name.lastIndex(of: "/") { return type(String(name[slash...].dropFirst())) }
    return isWord(name) ? Script(name: name, keys: [name]) : nil
  }

  private static func type(_ name: String) -> Script? {
    let parts = name.split(separator: ".").map(String.init)
    guard isWord(name), let last = parts.last else { return nil }
    let isGeneric = genericNames.contains(
      (last.hasSuffix("Kt") ? String(last.dropLast(2)) : last).lowercased())
    return Script(
      name: isGeneric ? parts.suffix(2).joined(separator: ".") : last,
      keys: [last, parts.prefix(2).joined(separator: ".")])
  }

  // MARK: What may be a name

  private static func looksLikeFile(_ word: String) -> Bool {
    guard !word.contains("://"), !word.hasPrefix("@") else { return false }
    return word.hasPrefix("/") || word.hasPrefix("./") || word.hasPrefix("../")
      || extensions.contains(where: word.hasSuffix) || word.contains("/") && !word.contains(":")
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

  /// Whether a word can be the name of a package, a class or a script of a package.
  private static func isWord(_ text: String) -> Bool {
    (1...100).contains(text.utf8.count)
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
