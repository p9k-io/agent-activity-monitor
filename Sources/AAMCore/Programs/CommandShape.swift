/// What a command line really runs: the script behind an interpreter, the program behind a
/// package runner, the class behind Java.
///
/// Arguments can hold anything, passwords included, so they stay inside. What comes out is the
/// name of a program, or whether a rule matches.
///
/// There are two readings. A rule only asks whether a word is there, so it takes the first
/// argument that is no option for the script and may be wrong now and then. A name is shown to a
/// person, so it is read the way the interpreter itself reads its command line, by `reading`.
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

  private static let interpreters: Set<String> = [
    "node", "bun", "deno", "python", "python3", "ruby", "tsx", "ts-node", "sh", "bash", "zsh",
  ]
  private static let runners: Set<String> = ["npm", "npx", "pnpm", "yarn", "bunx", "uv", "uvx"]
  private static let runnerVerbs: Set<String> = ["exec", "run", "dlx", "x", "tool"]
  private static let extensions = [
    ".mjs", ".cjs", ".mts", ".js", ".ts", ".py", ".sh", ".rb", ".exe",
  ]

  init(_ process: ProcessRecord) {
    self.process = process
    name = process.name
    programs = [name.lowercased()]
    texts = [name.lowercased()]
    trailing = process.arguments.dropFirst()

    var head = process.arguments.first.map(Self.program) ?? name.lowercased()
    if Self.hasPathTitle(process) {
      // Its last word is an argument, and that says nothing about what it is.
      let path = Self.programPath(inTitleOf: process) ?? name
      texts.append(Self.tellingPart(of: path).lowercased())
      head = Self.program(path)
      trailing = Self.words(behind: path, inTitleOf: process)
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
    // npm writes what it was asked to run over its own command line.
    if start()?.isTitle == true, let keys = reading.script?.keys {
      texts += keys.map { $0.lowercased() }
      programs.formUnion(keys.map(Self.program))
    }
  }

  /// Where the script or program name sits among the remaining arguments.
  private func scriptIndex(after head: String) -> Int? {
    // After zsh has ended its options, even a word beginning with a dash can be the file.
    if head == "zsh", let first = trailing.first, let grammar = CommandGrammar.of(head),
      grammar.isOption(first)
    {
      var search = Search(for: self, in: trailing, ofTitle: false, by: grammar, of: head)
      if search.script() != nil { return search.arguments.startIndex - 1 }
    }
    // A later -m may belong to a file, a module or code given with -c.
    if head.hasPrefix("python"), trailing.first?.hasPrefix("-") == true,
      let grammar = CommandGrammar.of("python")
    {
      var search = Search(for: self, in: trailing, ofTitle: false, by: grammar, of: "python")
      return search.script() == nil ? nil : search.arguments.startIndex - 1
    }
    return trailing.firstIndex { argument in
      !argument.hasPrefix("-")
        && !(Self.runners.contains(head) && Self.runnerVerbs.contains(argument))
    }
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
    return trailing.contains { argument in
      rule.arguments.contains(argument) || rule.argumentPrefixes.contains(where: argument.hasPrefix)
    }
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
