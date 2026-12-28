/// Puts names into commands that a person copies into a terminal.
public enum ShellText {
  /// A text as one word of a command. Nil when a terminal would not show what it is.
  public static func quoted(_ text: String) -> String? {
    guard text.unicodeScalars.allSatisfy(isShown) else { return nil }
    // A shell takes everything between two of these as it is, except for the mark itself.
    return "'" + text.replacing("'", with: #"'\''"#) + "'"
  }

  /// Whether a character stands for itself, and neither ends the line nor hides or turns around
  /// what is next to it.
  private static func isShown(_ character: Unicode.Scalar) -> Bool {
    switch character.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: false
    default: true
    }
  }
}
