extension CommandShape {
  static let kotlinCompiler = "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler"

  /// Looks for what an interpreter or a package runner was asked to run. It goes over the words
  /// behind it one after the other, the way that program reads them itself.
  struct Search {
    /// What is left to read.
    private(set) var arguments: ArraySlice<String>
    /// Only a command takes another command line. A module or class can have the same name.
    private(set) var runsCommand = false
    private(set) var stoppedAtArgumentFile = false
    private(set) var runsInlineCode = false
    private(set) var nodeWatches = false
    private var readingNodeMode = false

    private let shape: CommandShape
    private let grammar: CommandGrammar
    /// Whether these are the words of a title. That is one string, so whatever has a space in it is
    /// more than one word here.
    private let isTitle: Bool
    private var expected: CommandGrammar.Expected
    /// The runner and its commands, as a person says them: `npm run`.
    private var said: [String]
    private var hasVerb = false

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
      while let word = nextWord() {
        if case .end(let script) = step(over: word) { return script }
      }
      return nil
    }

    /// Even in place of a single option value, an argument file can supply the program too.
    private mutating func nextWord() -> String? {
      guard let word = arguments.popFirst() else { return nil }
      if grammar.readsArgumentFiles, CommandShape.hasArgumentFileMarker(word) {
        stoppedAtArgumentFile = true
        return nil
      }
      return word
    }

    private mutating func step(over word: String) -> Step {
      if readingNodeMode, word == "--" || !grammar.isOption(word) { return .end(nil) }
      if word == "-", said.first == "bash", !isTitle { return .end(fileOperand()) }
      if word == "--" {
        if expected == .file, !isTitle {
          guard grammar.fileAfterDoubleDash else { return .end(nil) }
          return .end(fileOperand())
        }
        guard let operand = nextWord(), !operand.isEmpty, !grammar.isOption(operand),
          !grammar.readsArgumentFiles
        else { return .end(nil) }
        return .end(script(calledBy: operand))
      }
      if word == "-" || word.isEmpty { return .end(nil) }
      if grammar.isOption(word) {
        // Nobody can tell where its value ends in a title.
        return isTitle ? .end(nil) : step(overOption: word)
      }
      if word.hasPrefix("+"), word == "+" || word == "+-" || word.contains("=") {
        return .end(nil)
      }
      // Only `uv tool run` has two verbs. In `deno run run` the second `run` is a file.
      if let next = grammar.verbs[word],
        !hasVerb || (said == ["uv", "tool"] && word == "run" && expected == .task)
      {
        return step(overVerb: word, before: next)
      }
      return expected == .nothing ? .goOn : .end(script(calledBy: word))
    }

    private mutating func step(overOption word: String) -> Step {
      if said.first == "node", CommandGrammar.nodeModes.contains(word) {
        readingNodeMode = true
        return .goOn
      }
      if said.first == "uv", word == "--script" {
        expected = .file
        hasVerb = true
        return .goOn
      }
      switch grammar.role(of: word) {
      case .alone:
        if said.first == "node", word == "--watch" { nodeWatches = true }
        return .goOn
      case .value:
        // No option is the value of another one. Something here is not as the grammar has it.
        guard let value = nextWord(), value == "-" || !value.hasPrefix("-") else {
          return .end(nil)
        }
        return .goOn
      case .file(let name):
        return .end((name ?? nextWord()).flatMap(shape.file))
      case .module(let name):
        return .end((name ?? nextWord()).flatMap(CommandShape.module))
      case .code:
        runsInlineCode = !readingNodeMode && hasInlineCode(after: word)
        // Java can take the name of the module to describe from an argument file.
        if grammar.readsArgumentFiles, grammar.codeOptions.contains(word) { _ = nextWord() }
        return .end(nil)
      case .unknown:
        // The next operand could be the value or the script. Its parameters cannot tell us
        // which. Only an immediate end of options leaves no operand in doubt.
        if arguments.first == "--" { return .goOn }
        return .end(nil)
      }
    }

    /// The grammar also stops at standard input, module descriptions and possible abbreviations.
    /// Only a definite request with a body tells us the caller supplied the program itself.
    private func hasInlineCode(after word: String) -> Bool {
      let option = String(word.prefix { $0 != "=" })
      let attached = word.dropFirst(option.count)
      guard attached.isEmpty || option.hasPrefix("--") else { return false }
      let body = attached.isEmpty ? arguments.first : String(attached.dropFirst())
      guard let body, !body.hasPrefix("-"), body.contains(where: { !$0.isWhitespace }) else {
        return false
      }
      switch option {
      case "--eval", "--print", "--command", "-e", "-p", "-E", "-r", "-R", "-B":
        return true
      case "-c":
        return grammar.isShell || said.first == "python" || said.first == "fish"
      case "eval":
        return said.first == "deno"
      default: return false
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
        if flags.contains("c") || flags.contains("+") {
          runsInlineCode = hasInlineCode(after: word)
          return nil
        }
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
      guard let file = nextWord(), !file.isEmpty else { return nil }
      if file.hasPrefix("-") || file.hasPrefix("+") {
        guard !["-", "+", "--", "+-"].contains(file), !file.contains("=") else { return nil }
        return shape.file(file, afterOptions: true)
      }
      return script(calledBy: file)
    }

    private mutating func step(overVerb word: String, before next: CommandGrammar.Expected) -> Step
    {
      if next == .code {
        runsInlineCode = !isTitle && hasInlineCode(after: word)
        return .end(nil)
      }
      if !grammar.silentVerbs.contains(word) { said.append(word) }
      guard next == .nothing else {
        (expected, hasVerb) = (next, true)
        return .goOn
      }
      guard let name = nextWord(), !name.isEmpty, !name.hasPrefix("-") else {
        return .end(nil)
      }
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
