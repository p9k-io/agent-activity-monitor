extension CommandShape {
  static let kotlinCompiler = "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler"

  /// Looks for what an interpreter or a package runner was asked to run. It goes over the words
  /// behind it one after the other, the way that program reads them itself.
  struct Search {
    /// What is left to read.
    private(set) var arguments: ArraySlice<String>
    /// Only a command takes another command line. A module or class can have the same name.
    private(set) var runsCommand = false

    private let shape: CommandShape
    private let grammar: CommandGrammar
    /// Whether these are the words of a title. That is one string, so whatever has a space in it is
    /// more than one word here.
    private let isTitle: Bool
    private var expected: CommandGrammar.Expected
    /// The runner and its commands, as a person says them: `npm run`.
    private var said: [String]
    private var hasVerb = false
    /// Whether there was something the grammar does not know. What comes next may belong to that.
    private var isInDoubt = false
    /// Whether there was a word since then that may do so, or that may be the program already.
    private var hasPassed = false

    private enum Step {
      case goOn
      /// Without a script when there is none, and when nobody can tell which word it is.
      case end(Script?)
    }

    init(
      for shape: CommandShape, in arguments: ArraySlice<String>, ofTitle isTitle: Bool,
      by grammar: CommandGrammar, of family: String
    ) {
      self.shape = shape
      self.arguments = arguments
      self.isTitle = isTitle
      self.grammar = grammar
      expected = grammar.expects
      said = [family]
    }

    /// Takes the script and everything before it off the arguments.
    mutating func script() -> Script? {
      if said.first == "zsh", !isTitle { return zshScript() }
      while let word = arguments.popFirst() {
        if case .end(let script) = step(over: word) { return script }
      }
      return nil
    }

    private mutating func step(over word: String) -> Step {
      if word == "--" {
        if expected == .file, !isTitle {
          guard grammar.fileAfterDoubleDash, !hasPassed else { return .end(nil) }
          return .end(fileOperand())
        }
        // Whatever follows is no option any more, and no value of one.
        isInDoubt = isInDoubt && hasPassed
        return arguments.first?.hasPrefix("-") == true ? .end(nil) : .goOn
      }
      if word == "-" || word.isEmpty { return .end(nil) }
      if grammar.isOption(word) {
        // Nobody can tell where its value ends in a title.
        return isTitle ? .end(nil) : step(overOption: word)
      }
      if word.hasPrefix("+"), word == "+" || word == "+-" || word.contains("=") {
        return .end(nil)
      }
      if !(said.first == "uv" && expected == .file), let next = grammar.verbs[word] {
        return step(overVerb: word, before: next)
      }
      if grammar.readsArgumentFiles, word.hasPrefix("@") {
        // The program may be named in there.
        (isInDoubt, hasPassed) = (true, true)
        return .goOn
      }
      if isInDoubt { return step(overDoubtful: word) }
      return expected == .nothing ? .goOn : .end(script(calledBy: word))
    }

    private mutating func step(overOption word: String) -> Step {
      if said.first == "uv", word == "--script" {
        expected = .file
        return .goOn
      }
      switch grammar.role(of: word) {
      case .alone: return .goOn
      case .value:
        // No option is the value of another one. Something here is not as the grammar has it.
        guard let value = arguments.popFirst(), value == "-" || !value.hasPrefix("-") else {
          return .end(nil)
        }
        return .goOn
      case .file(let name):
        return .end(hasPassed ? nil : (name ?? arguments.popFirst()).flatMap(shape.file))
      case .module(let name):
        return .end(hasPassed ? nil : (name ?? arguments.popFirst()).flatMap(CommandShape.module))
      case .code: return .end(nil)
      case .unknown:
        isInDoubt = true
        // Behind a word that may be the program already, it is rather one of its arguments.
        return hasPassed ? .end(nil) : .goOn
      }
    }

    /// Only the last setting counts. With standard input on, even a word that looks like a
    /// script is a positional parameter. Never read past the end of options looking for `+s`.
    private mutating func zshScript() -> Script? {
      var stdin = false
      while let word = arguments.first, grammar.isOption(word) {
        arguments = arguments.dropFirst()
        if word == "--emulate" {
          guard let mode = arguments.popFirst(), ["sh", "ksh", "zsh", "csh"].contains(mode)
          else { return nil }
          continue
        }
        let enable = word.hasPrefix("-")
        let body = word.dropFirst()
        if body.isEmpty || body == "-" { break }
        // Long options start with `--` or `+-`. An `o` in a short cluster takes the
        // rest of that word as its name, or the next word if nothing follows it.
        let long = body.first == "-"
        let flags = long ? body.prefix(0) : body.prefix { $0 != "o" }
        if flags.contains("c") || flags.contains("+") { return nil }
        if flags.contains("s") { stdin = enable }
        if flags.last == "-" { break }
        if flags.contains("-") { return nil }
        if flags.endIndex != body.endIndex {
          var option = body[flags.endIndex...].dropFirst()
          if option.isEmpty {
            guard let value = arguments.popFirst(), !grammar.isOption(value) else { return nil }
            option = value[...]
          }
          let name = option.lowercased().filter { $0 != "_" && $0 != "-" }
          switch name {
          case "shinstdin", "stdin": stdin = enable
          case "noshinstdin", "nostdin": stdin = !enable
          default:
            if name.count < 2 || name.contains("stdin") { return nil }
          }
        }
        if flags.contains("b") { break }
      }
      return stdin ? nil : fileOperand()
    }

    /// Once options end, even a switch or verb can be the file. A second marker is ambiguous.
    private mutating func fileOperand() -> Script? {
      guard let file = arguments.popFirst(), !file.isEmpty else { return nil }
      if file.hasPrefix("-") || file.hasPrefix("+") {
        guard !["-", "+", "--", "+-"].contains(file), !file.contains("=") else { return nil }
        return shape.file(file, afterOptions: true)
      }
      return script(calledBy: file)
    }

    private mutating func step(overVerb word: String, before next: CommandGrammar.Expected) -> Step
    {
      if next == .code { return .end(nil) }
      if !grammar.silentVerbs.contains(word) { said.append(word) }
      guard next == .nothing else {
        (expected, hasVerb) = (next, true)
        return .goOn
      }
      guard let name = arguments.popFirst(), !name.isEmpty, !name.hasPrefix("-") else {
        return .end(nil)
      }
      return .goOn
    }

    /// Only what is hardly anything else than a program counts now.
    private mutating func step(overDoubtful word: String) -> Step {
      switch expected {
      case .type:
        if CommandShape.looksLikeType(word) { return .end(CommandShape.type(word)) }
      case .file, .package, .fileOrTask:
        if CommandShape.endsLikeScript(word) {
          // Of two, either can be the program, and the other one something else.
          let isOnlyOne = !arguments.contains(where: CommandShape.endsLikeScript)
          return .end(isOnlyOne ? shape.file(word) : nil)
        }
      case .task, .nothing, .code: break
      }
      if hasPassed { return .end(nil) }
      hasPassed = true
      return .goOn
    }

    /// What a word names where the program has to stand.
    private mutating func script(calledBy word: String) -> Script? {
      if expected != .task {
        if let scheme = grammar.packageSchemes.first(where: word.hasPrefix) {
          return CommandShape.package(at: word.dropFirst(scheme.count))
        }
        let isCommandLine = grammar.passesWordsToShell && word.contains(where: \.isWhitespace)
        runsCommand = expected == .package && !grammar.namesProgramsOfPackages
        if !isCommandLine, CommandShape.looksLikeFile(word) {
          guard let file = path(from: word) else { return nil }
          if said.first == "node" {
            runsCommand = CommandShape.isNodeWrapper(file)
          } else if runsCommand && CommandShape.endsLikeScript(file) {
            runsCommand = false
          }
          return shape.file(file)
        }
      }
      switch expected {
      case .file: return shape.file(word)
      case .type:
        // kotlinc starts a preloader with its own class path before the compiler's main class.
        if word == "org.jetbrains.kotlin.preloading.Preloader", arguments.first == "-cp",
          arguments.dropFirst(2).first == CommandShape.kotlinCompiler
        {
          arguments = arguments.dropFirst(3)
          return CommandShape.type(CommandShape.kotlinCompiler)
        }
        return CommandShape.type(word)
      case .package:
        let hasProgram = grammar.namesProgramsOfPackages
        return CommandShape.package(hasProgram ? String(word.prefix { $0 != ":" }) : word)
      case .task, .fileOrTask:
        guard CommandShape.isTask(word) else { return nil }
        let isFromPackage = grammar.isPackageScript(word, afterVerb: hasVerb)
        return Script(
          name: (said + [word]).joined(separator: " "),
          path: isFromPackage ? shape.path(to: "package.json") : nil)
      case .nothing, .code: return nil
      }
    }

    /// The path that begins with this word. In a title it may go on behind the next space, and it is
    /// nil when nobody can tell.
    private mutating func path(from word: String) -> String? {
      guard isTitle, !arguments.isEmpty, !CommandShape.endsLikeScript(word) else { return word }
      let title = ([word] + arguments).joined(separator: " ")
      let path = CommandShape.programPath(in: title, of: shape.process)
      arguments = arguments.dropFirst(path?.filter { $0 == " " }.count ?? 0)
      return path
    }
  }
}
