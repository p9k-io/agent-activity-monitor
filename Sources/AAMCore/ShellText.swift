import Foundation

/// Puts names into what a terminal shows and into commands that a person copies into one.
///
/// A process, a Session or a Project can be called anything, also what a terminal takes for a
/// command of its own: to change colours, to go back over what it has shown, to give the window
/// another title.
public enum ShellText {
  /// A text as one word of a command. Nil when a terminal would not show what it is.
  public static func quoted(_ text: String) -> String? {
    guard text.unicodeScalars.allSatisfy(isShown) else { return nil }
    // A shell takes everything between two of these marks as it is, except for the mark itself, and
    // the shell fish also the backslash. It does not know that a character can consist of more than
    // one, so neither may this: together with an accent the mark would be another one.
    var word = String.UnicodeScalarView("'".unicodeScalars)
    for character in text.unicodeScalars {
      if character == "'" || character == "\\" {
        word.append(contentsOf: ["'", "\\", character, "'"])
      } else {
        word.append(character)
      }
    }
    word.append("'")
    return String(word)
  }

  /// Whether every shell takes a text for one word without any quotes, and no command for an
  /// option.
  public static func isPlainWord(_ text: String) -> Bool {
    !text.isEmpty && !text.hasPrefix("-")
      && text.utf8.allSatisfy { byte in
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
          UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
          true
        default: false
        }
      }
  }

  /// A text in one line that shows what it is and does nothing else. What a terminal would take
  /// for a command is left out.
  public static func printable(_ text: String) -> String {
    guard !text.unicodeScalars.allSatisfy(isShown) else { return text }
    var printable = String.UnicodeScalarView()
    for character in text.replacing(command, with: "").unicodeScalars {
      if isShown(character) {
        printable.append(character)
      } else if character.properties.isWhitespace {
        printable.append(" ")
      }
    }
    return String(printable)
  }

  /// JSON that can be shown in a terminal. Whatever would not show there is written as its number,
  /// so whoever reads the JSON gets the same as before.
  public static func escapedJSON(_ json: String) -> String {
    guard !json.unicodeScalars.allSatisfy(isShownInJSON) else { return json }
    var escaped = ""
    for character in json.unicodeScalars {
      if isShownInJSON(character) {
        escaped.unicodeScalars.append(character)
      } else {
        for unit in String(character).utf16 { escaped += String(format: "\\u%04x", unit) }
      }
    }
    return escaped
  }

  /// Between two values a new line is only layout. Inside of one the encoder has escaped it.
  private static func isShownInJSON(_ character: Unicode.Scalar) -> Bool {
    character == "\n" || isShown(character)
  }

  /// Whether a character stands for itself, and neither ends the line nor hides or turns around
  /// what is next to it.
  private static func isShown(_ character: Unicode.Scalar) -> Bool {
    if character.isASCII { return (0x20..<0x7F).contains(character.value) }
    return switch character.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: false
    default: true
    }
  }

  /// What a terminal takes for one command, up to its end: one for colours and the cursor, one
  /// that comes with a text, and any other.
  private static var command: some RegexComponent {
    #/
      (?: \x1B\[ | \x9B ) [0-?]* [\ -\/]* [@-~]
      | (?: \x1B[\]PX^_] | [\x90\x98\x9D-\x9F] ) [^\x07\x1B\x9C]* (?: \x07 | \x1B\\ | \x9C )
      | \x1B [\ -\/]* [0-~]
    /#
    .matchingSemantics(.unicodeScalar)
  }
}
