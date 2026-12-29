/// Takes the code for a shell apart into its commands, as far as it takes to tell where each of
/// them begins.
///
/// The words of a command are those the shell would make of them. What a variable or another
/// command puts into a word nobody can tell. A character that is in no path stands for it.
struct ShellCode {
  /// A program and its arguments.
  struct Command {
    let words: [String]
    /// Where it runs. Nil when nobody can tell.
    let directory: String?
  }

  /// They may stand in front of a command and are no part of it. The last ones are those of fish.
  private static let passedOver: Set<String> = [
    "if", "then", "elif", "else", "fi", "while", "until", "do", "done", "esac", "!", "{", "}",
    "coproc", "begin", "end", "and", "or", "not",
  ]
  /// How deep one thing may lie in another. Nobody writes code that goes deeper.
  private static let deepest = 24
  /// Stands for what nobody can tell.
  private static let unknown = "\0"

  private let text: [Unicode.Scalar]
  private let home: String?
  private var directory: String?
  private var depth: Int
  private var position = 0
  /// What ends each text that begins on the next line, and whether tabs may stand before that.
  private var documents: [(end: String, isIndented: Bool)] = []
  private var commands: [Command] = []

  private init(_ code: String, in directory: String?, home: String?, depth: Int = 0) {
    text = Array(code.unicodeScalars)
    self.home = home
    self.directory = directory
    self.depth = depth
  }

  /// - Parameters:
  ///   - directory: The folder it starts in.
  ///   - home: The home folder of whoever it runs for.
  static func commands(in code: String, from directory: String?, home: String?) -> [Command] {
    var code = ShellCode(code, in: directory, home: home)
    code.readCommands()
    return code.commands
  }

  // MARK: Commands

  /// Reads to the end, or to the parenthesis that closes a group of commands.
  private mutating func readCommands(isGroup: Bool = false) {
    guard depth < Self.deepest else {
      position = text.count
      return
    }
    depth += 1
    defer { depth -= 1 }
    var words: [String] = []
    // How many `case` have not come to their end.
    var choices = 0

    func endCommand() {
      guard let program = words.first else { return }
      commands.append(Command(words: words, directory: directory))
      if program == "cd" { enterFolder(words.dropFirst()) }
      words = []
    }

    while let scalar = next {
      switch scalar {
      case " ", "\t": position += 1
      case "\\" where isNext("\\\n"): position += 2
      case "#": skipLine()
      case "\n":
        endCommand()
        position += 1
        skipDocuments()
      case ";":
        endCommand()
        if take(";;&") || take(";;") || take(";&") || take(";|") {
          if choices > 0 { skipPattern() }
        } else {
          position += 1
        }
      case "&" where !isNext("&>"), "|":
        endCommand()
        position += 1
      case ")":
        endCommand()
        position += 1
        if isGroup { return }
      case "(" where words.isEmpty && !isNext("(("):
        position += 1
        readGroup()
      case "(":
        let start = position
        skipParentheses()
        // Behind the only word, and with nothing in them, they make it the name of a function.
        if words.count == 1, text[start..<position].allSatisfy(Self.endsWord) { words = [] }
      case "<", ">", "&":
        if take("<(") || take(">(") {
          readGroup()
          if !words.isEmpty { words.append(Self.unknown) }
        } else {
          skipRedirection()
        }
      default:
        let word = readWord()
        // It may be the number of what goes somewhere else.
        if next == "<" || next == ">", word.allSatisfy(\.isNumber) { break }
        if !words.isEmpty {
          words.append(word)
          guard words.count == 3, words[0] == "case", word == "in" else { break }
          words = []
          choices += 1
          skipPattern()
        } else if word == "[[" {
          skipCondition()
        } else if word == "function" {
          skipBlanks()
          _ = readWord()
        } else if Self.passedOver.contains(word) {
          if word == "esac" { choices -= 1 }
        } else if !Self.isVariable(word) {
          words = [word]
        }
      }
    }
    endCommand()
  }

  /// Reads commands that keep to themselves which folder they go to.
  private mutating func readGroup() {
    let before = directory
    readCommands(isGroup: true)
    directory = before
  }

  /// Follows `cd`.
  private mutating func enterFolder(_ arguments: ArraySlice<String>) {
    if let folder = arguments.first(where: { !$0.hasPrefix("-") }) {
      directory = CommandShape.path(to: folder, in: directory)
    } else {
      // With only a dash it goes back to where it was before.
      directory = arguments.contains("-") ? nil : home
    }
    if directory?.contains(Self.unknown) == true { directory = nil }
  }

  /// `NAME=value`, which can stand in front of a command, or alone.
  private static func isVariable(_ word: String) -> Bool {
    guard let sign = word.firstIndex(of: "=") else { return false }
    let name = word[..<sign].unicodeScalars
    return !name.isEmpty && name.allSatisfy { isInName($0) || "+[]".unicodeScalars.contains($0) }
  }

  // MARK: What is no command

  private var next: Unicode.Scalar? { position < text.count ? text[position] : nil }

  private func isNext(_ part: String) -> Bool {
    text[position...].starts(with: part.unicodeScalars)
  }

  /// Passes over this if it is what comes next, and tells whether it was.
  private mutating func take(_ part: String) -> Bool {
    guard isNext(part) else { return false }
    position += part.unicodeScalars.count
    return true
  }

  private static func endsWord(_ scalar: Unicode.Scalar) -> Bool {
    " \t\n;&|()<>".unicodeScalars.contains(scalar)
  }

  private mutating func skipBlanks() { while next == " " || next == "\t" { position += 1 } }

  private mutating func skipLine() { while let scalar = next, scalar != "\n" { position += 1 } }

  /// Passes over `> file` and the like, and remembers what ends a text on the next lines.
  private mutating func skipRedirection() {
    let start = position
    while let scalar = next, "<>&|".unicodeScalars.contains(scalar) { position += 1 }
    let isDocument = text[start..<position].elementsEqual("<<".unicodeScalars)
    let isIndented = isDocument && take("-")
    skipBlanks()
    let file = readWord()
    if isDocument { documents.append((file, isIndented)) }
  }

  /// Passes over the texts that commands of the last line read.
  private mutating func skipDocuments() {
    for document in documents {
      while next != nil {
        let start = position
        skipLine()
        let line = text[start..<position].drop { document.isIndented && $0 == "\t" }
        _ = take("\n")
        if line.elementsEqual(document.end.unicodeScalars) { break }
      }
    }
    documents = []
  }

  /// Passes over what a branch of `case` is for. When there is no other branch, `esac` is next.
  private mutating func skipPattern() {
    while let scalar = next {
      if scalar == "#" {
        skipLine()
      } else if Self.endsWord(scalar) {
        position += 1
        if scalar == ")" { return }
      } else {
        let start = position
        guard readWord() == "esac" else { continue }
        position = start
        return
      }
    }
  }

  /// Passes over what is between `[[` and `]]`.
  private mutating func skipCondition() {
    while let scalar = next {
      if Self.endsWord(scalar) { position += 1 } else if readWord() == "]]" { return }
    }
  }

  /// Passes over the parenthesis that is next, and everything up to the one that closes it.
  private mutating func skipParentheses() {
    depth += 1
    defer { depth -= 1 }
    if depth > Self.deepest { position = text.count }
    var open = 0
    while let scalar = next {
      if scalar == "(" { open += 1 }
      if scalar == ")" { open -= 1 }
      if Self.endsWord(scalar) { position += 1 } else { _ = readPart() }
      if open == 0 { return }
    }
  }

  // MARK: Words

  private mutating func readWord() -> String {
    var word = ""
    if take("~") {
      // Everything else behind it is about somebody else.
      let isOwn = next.map { $0 == "/" || Self.endsWord($0) } ?? true
      word = isOwn ? home ?? Self.unknown : Self.unknown
    }
    while let scalar = next {
      if scalar == "(", word.hasSuffix("=") {
        // A list of values.
        skipParentheses()
      } else if Self.endsWord(scalar) {
        break
      } else {
        word += readPart()
      }
    }
    return word
  }

  /// Reads something in quotation marks, something that stands for something else, or a character.
  private mutating func readPart() -> String {
    guard let scalar = next else { return "" }
    position += 1
    switch scalar {
    case "\\":
      guard let kept = next else { return Self.unknown }
      position += 1
      return kept == "\n" ? "" : String(kept)
    case "'": return readQuotation()
    case "\"": return readText()
    case "`": return readOldGroup()
    case "$": return readValue()
    default: return String(scalar)
    }
  }

  /// Reads up to the next single quotation mark. Nothing before that has a meaning.
  private mutating func readQuotation() -> String {
    let start = position
    while let scalar = next, scalar != "'" { position += 1 }
    let quoted = String(String.UnicodeScalarView(text[start..<position]))
    return take("'") ? quoted : Self.unknown
  }

  /// Reads up to the next double quotation mark. Few characters before that have a meaning.
  private mutating func readText() -> String {
    var quoted = ""
    while let scalar = next {
      switch scalar {
      case "\"":
        position += 1
        return quoted
      case "\\" where !["\\$", "\\`", "\\\"", "\\\\", "\\\n"].contains(where: isNext),
        "$" where isNext("$\"") || isNext("$'"):
        position += 1
        quoted.unicodeScalars.append(scalar)
      case "\\", "$", "`": quoted += readPart()
      default:
        position += 1
        quoted.unicodeScalars.append(scalar)
      }
    }
    return Self.unknown
  }

  /// Reads the commands between two backticks. A backslash keeps a backtick for those in between.
  private mutating func readOldGroup() -> String {
    var code = ""
    while let scalar = next, scalar != "`" {
      let isKept = isNext("\\`") || isNext("\\\\") || isNext("\\$")
      if isKept { position += 1 }
      code.unicodeScalars.append(isKept ? text[position] : scalar)
      position += 1
    }
    if take("`") {
      var group = ShellCode(code, in: directory, home: home, depth: depth)
      group.readCommands()
      commands += group.commands
    }
    return Self.unknown
  }

  /// Reads what is behind a dollar sign, and gives what the shell puts in its place.
  private mutating func readValue() -> String {
    if isNext("((") {
      skipParentheses()
    } else if take("(") {
      readGroup()
    } else if take("\"") {
      return readText()
    } else if take("'") {
      while let scalar = next, scalar != "'" { position += scalar == "\\" ? 2 : 1 }
      position = min(position + 1, text.count)
    } else if take("{") {
      if readBraces() == "HOME" { return home ?? Self.unknown }
    } else {
      let start = position
      while let scalar = next, Self.isInName(scalar) { position += 1 }
      if text[start..<position].elementsEqual("HOME".unicodeScalars) { return home ?? Self.unknown }
      // Some names are a single character that is in no other one.
      if start == position {
        guard let scalar = next, "?!#$@*-".unicodeScalars.contains(scalar) else { return "$" }
        position += 1
      }
    }
    return Self.unknown
  }

  /// Reads the name of a variable, and what is to be done with its value.
  private mutating func readBraces() -> String {
    depth += 1
    defer { depth -= 1 }
    if depth > Self.deepest { position = text.count }
    var name = ""
    while next != nil {
      if take("}") { return name }
      name += readPart()
    }
    return Self.unknown
  }

  private static func isInName(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar {
    case "a"..."z", "A"..."Z", "0"..."9", "_": true
    default: false
    }
  }
}
