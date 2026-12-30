/// What a command line really runs: the script behind an interpreter, the program behind a
/// package runner, the class behind Java.
///
/// Arguments can hold anything, passwords included, so they stay inside. What comes out is the
/// name of a program, or whether a rule matches.
///
/// Rules and displayed names must agree where the script stands. Otherwise a parameter can
/// change the recorded name even when it never appears on screen.
struct CommandShape {
  let process: ProcessRecord
  /// The file name of the executable.
  let name: String
  /// The executable and every script it was asked to run, without extensions and versions.
  private var programs: Set<String>
  /// The executable name and the script names as they were written.
  private var texts: [String]
  /// The arguments after the last program.
  private var trailing: ArraySlice<String>
  private(set) var nestedNode: Reading?

  private static let interpreters: Set<String> = [
    "node", "bun", "deno", "python", "python3", "ruby", "tsx", "ts-node", "sh", "bash", "zsh",
  ]
  private static let runners: Set<String> = ["npm", "npx", "pnpm", "yarn", "bunx", "uv", "uvx"]
  private static let extensions = [
    ".mjs", ".cjs", ".mts", ".js", ".ts", ".py", ".sh", ".rb", ".exe",
  ]

  init(_ process: ProcessRecord) {
    self.process = process
    name = process.name
    programs = [name.lowercased()]
    texts = [name.lowercased()]
    trailing = process.arguments.dropFirst()

    // The last component of a whole title may belong to a pattern or an option value.
    // Keep the words for argument matching; only the strict reading supplies program names.
    let start = start()
    let title = start.flatMap { $0.isTitle ? $0 : nil }
    var head = title?.family ?? process.arguments.first.map(Self.program) ?? name.lowercased()
    if Self.hasPathTitle(process) {
      // Its last word is an argument, and that says nothing about what it is.
      let path = Self.programPath(inTitleOf: process) ?? name
      texts.append(Self.tellingPart(of: path).lowercased())
      head = Self.program(path)
      trailing = Self.words(behind: path, inTitleOf: process)
      // Dropping the extension can turn a personal script into a runner.
      if Self.interpreters.contains(head) || Self.runners.contains(head),
        file(path)?.keys.isEmpty == true
      {
        programs.insert(head)
        return
      }
    }
    programs.insert(head)
    // An interpreter runs a script, and a package runner runs a program that may be one again.
    for _ in 0..<3 where Self.interpreters.contains(head) || Self.runners.contains(head) {
      guard let index = scriptIndex(after: head) else { break }
      let script = trailing[index]
      texts.append(Self.tellingPart(of: script).lowercased())
      let outer = head
      head = Self.program(script)
      programs.insert(head)
      let words = trailing
      trailing = words[(index + 1)...]
      guard Self.interpreters.contains(head) || Self.runners.contains(head) else { break }
      if outer == "node" {
        guard Self.isNodeWrapper(script) else { break }
        continue
      }
      guard Self.runners.contains(outer) || outer == "bun",
        let grammar = CommandGrammar.of(outer)
      else { break }
      // Only a runner can introduce a further program. Its options may instead name a module.
      var search = Search(for: self, in: words, ofTitle: false, by: grammar, of: outer)
      guard search.script() != nil, search.runsCommand, search.arguments.startIndex == index + 1
      else { break }
    }
    if let title {
      let reading = reading
      if title.script == nil, let keys = reading.script?.keys {
        texts += keys.map { $0.lowercased() }
        programs.formUnion(keys.map(Self.program))
      }
      // Include a leading watch switch in the quick check even after finding a script.
      if reading.interpreter == "node" { trailing = title.arguments }
    }
    // Keep the program matches above. Only argument rules need the runner's command
    // boundary, and only when its grammar actually leads to Node.
    if let start, let runner = packageRunnerTitle(start) {
      let inner = reading(from: runner, forRules: true)
      if inner.interpreter == "node" {
        nestedNode = inner
        trailing = runner.arguments
      }
    }
  }

  /// Where the script or program name sits among the remaining arguments.
  private func scriptIndex(after head: String) -> Int? {
    // Skipping every dash can make a private argument look like the program after `--`.
    // Use the same boundary for rules and names, including code, modules and standard input.
    let family = head == "python3" ? "python" : head
    guard let first = trailing.first, let grammar = CommandGrammar.of(family) else { return nil }
    if !grammar.isOption(first), grammar.verbs[first] == nil { return trailing.startIndex }
    var search = Search(for: self, in: trailing, ofTitle: false, by: grammar, of: family)
    return search.script() == nil ? nil : search.arguments.startIndex - 1
  }

  /// The name of a program as the rules know it: last path component, no version, no extension.
  private static func program(_ text: String) -> String {
    var name = text.lastComponent.withoutPackaging
    if let version = name.dropFirst().firstIndex(of: "@") {
      name = String(name[..<version])
    }
    for suffix in extensions where name.hasSuffix(suffix) {
      name = String(name.dropLast(suffix.count))
      break
    }
    return name.lowercased()
  }

  // MARK: Rules

  func matches(_ rule: ProcessClassifier.Rule) -> Bool {
    if !rule.programs.isDisjoint(with: programs) { return true }
    if rule.executables.contains(name) { return true }
    if !rule.hosted.isEmpty, hosts(rule.hosted) { return true }
    if !rule.jobs.isEmpty, does(rule.jobs) { return true }
    if rule.pathContains.contains(where: process.executablePath.containsBytes(of:)) { return true }
    if rule.namePrefixes.contains(where: name.hasPrefix) { return true }
    if rule.nameContains.contains(where: name.containsBytes(of:)) { return true }
    if texts.contains(where: { Self.says($0, rule) }) { return true }
    let allowed =
      rule.argumentsRequireProgram.isEmpty
      || !rule.argumentsRequireProgram.isDisjoint(with: programs)
      || hosts(rule.argumentsRequireProgram)
    guard allowed else { return false }
    func matches(_ argument: String) -> Bool {
      rule.arguments.contains(argument) || rule.argumentPrefixes.contains(where: argument.hasPrefix)
    }
    let matchesArgument = trailing.contains(where: matches)
    guard
      matchesArgument || (rule.checksNodeWatch && process.arguments.dropFirst().contains("--watch"))
    else { return false }
    let reading = reading(forRules: true)
    if rule.checksNodeWatch && reading.nodeWatches { return true }
    if reading.interpreter == "node" { return reading.nodeArgumentsMatch(matches) }
    // A switch after an argument file may belong to a program named inside the file.
    return matchesArgument && !reading.stoppedAtArgumentFile
  }

  /// Java reads the first byte even when the next mark joins the at sign in one character.
  static func hasArgumentFileMarker(_ word: String) -> Bool {
    word.utf8.first == UInt8(ascii: "@")
  }

  /// Whether a name alone would make something one of a kind. It can be written as programs are,
  /// `mock-db`, or as code is, `mockDb` and `KVStore`.
  static func isCalled(_ name: String, like rule: ProcessClassifier.Rule) -> Bool {
    says(name.lowercased(), rule) || says(inWords(name), rule)
  }

  private static func says(_ text: String, _ rule: ProcessClassifier.Rule) -> Bool {
    rule.textContains.contains(where: text.containsBytes)
      || rule.words.contains { contains(word: $0, in: text) }
      || rule.wordEndings.contains { contains(word: $0, in: text, orAtItsEnd: true) }
  }

  /// `mockDb` and `KVStore` as `mock-db` and `kv-store`.
  private static func inWords(_ name: String) -> String {
    let letters = Array(name)
    var words = ""
    for (place, letter) in letters.enumerated() {
      let isLastCapital = letters.dropFirst(place + 1).first?.isLowercase == true
      if place > 0, letter.isUppercase, !letters[place - 1].isUppercase || isLastCapital {
        words += "-"
      }
      words.append(letter)
    }
    return words.lowercased()
  }

  /// Whether the command line asks one of these programs for one of its jobs.
  private func does(_ jobs: [String: Set<String>]) -> Bool {
    let reading = reading
    let names = reading.interpreter == nil ? [name] : reading.script?.keys ?? []
    return names.contains { name in
      guard let commands = jobs[name] else { return false }
      return commands.isEmpty || reading.command(among: commands) != nil
    }
  }

  /// Whether Java or .NET was asked to run one of `names`.
  private func hosts(_ names: Set<String>) -> Bool {
    guard name == "java" || name == "dotnet", let script = reading.script else { return false }
    return !names.isDisjoint(with: script.keys)
  }

  /// Whether `word` occurs in `text` with no letter or digit right before or after it.
  ///
  /// - Parameter orAtItsEnd: Whether it may also be the end of a longer word.
  private static func contains(
    word: String, in text: String, orAtItsEnd: Bool = false
  ) -> Bool {
    guard text.containsBytes(of: word) else { return false }
    var search = text[...]
    while let range = search.range(of: word) {
      let before =
        range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : nil
      let after = range.upperBound < text.endIndex ? text[range.upperBound] : nil
      if orAtItsEnd || !isWordCharacter(before), !isWordCharacter(after) { return true }
      search = search[range.upperBound...]
    }
    return false
  }

  private static func isWordCharacter(_ character: Character?) -> Bool {
    guard let character else { return false }
    return character.isLetter || character.isNumber
  }
}
