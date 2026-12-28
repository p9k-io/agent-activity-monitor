import AAMCore
import Foundation
import Testing

/// A process, a Session or a Project can be called anything, also what a terminal takes for a
/// command.
struct ShellTextTests {
  static let names: [(name: String, printed: String)] = [
    ("Fix the login", "Fix the login"),
    ("Příliš žluťoučký kůň 漢字 🚀", "Příliš žluťoučký kůň 漢字 🚀"),
    // It changes the colour, moves the cursor and clears the screen.
    ("a\u{1B}[31mb\u{1B}[2;5Hc\u{1B}[2Jd", "abcd"),
    ("a\u{9B}31mb", "ab"),
    // It gives the window another title, or puts something on the clipboard.
    ("a\u{1B}]0;title\u{7}b", "ab"),
    ("a\u{1B}]52;c;eA==\u{1B}\\b\u{9D}0;title\u{9C}c", "abc"),
    // It resets the terminal.
    ("a\u{1B}cb", "ab"),
    // These never end, so nobody knows what of the name belongs to them.
    ("a\u{1B}]0;title", "a0;title"),
    ("a\u{1B}[31", "a31"),
    ("a\u{1B}", "a"),
    ("a\u{0}b\u{7}c\u{7F}d\u{84}e", "abcde"),
    ("one\ntwo\r\nthree\tfour\u{2028}five\u{85}six", "one two  three four five six"),
    // It turns around or hides what stands next to it.
    ("a\u{202E}b\u{200B}c\u{2066}d\u{FEFF}e", "abcde"),
  ]

  @Test(arguments: names)
  func `a name is printed without what a terminal would do instead of showing it`(
    name: String, printed: String
  ) {
    #expect(ShellText.printable(name) == printed)
  }

  @Test(arguments: names)
  func `JSON shows every character, and whoever reads it gets the name as it is`(
    name: String, printed: String
  ) throws {
    let text = ShellText.escapedJSON(
      String(decoding: try JSONEncoder().encode([name]), as: UTF8.self))

    #expect(text.unicodeScalars.allSatisfy { ShellText.printable(String($0)) == String($0) })
    #expect(try JSONDecoder().decode([String].self, from: Data(text.utf8)) == [name])
  }

  /// Nothing at all, letters with and without their accents, digits of other scripts, and every
  /// other character that a real name has.
  @Test(arguments: [
    "", "com.example.sync", "two  words", "-w", "/Volumes/a_b-c.d:e@f+g,h=i(j)", "Příliš 漢字 ٣",
    "Pr\u{30C}i\u{301}lis\u{30C}", "a\u{D4E}",
  ])
  func `a text is one word of a command`(text: String) throws {
    let quoted = try #require(ShellText.quoted(text))

    #expect(Array(quoted.unicodeScalars) == Array("'\(text)'".unicodeScalars))
  }

  /// What some shell takes for more than itself between two quotation marks as well: the mark, in
  /// PowerShell also whatever looks like one, the backslash in fish and the exclamation mark in
  /// tcsh. The rest means something to a shell everywhere else, and no real name needs it. The last
  /// ones do not show.
  @Test(
    arguments: (##"!"#$%&'*;<>?[\]^`{|}~"##
      + "\u{2018}\u{2019}\u{201A}\u{201B}\u{201C}\u{201D}\u{201E}\u{AB}\u{2039}\u{FF07}\u{FF01}\u{2028}🚀"
      + "\n\t\u{1B}\u{85}\u{200B}\u{202E}\u{3164}\u{FE0F}\u{34F}").unicodeScalars.map(String.init))
  func `a text that a shell could read in a way of its own is put into no command`(
    character: String
  ) {
    #expect(ShellText.quoted(character) == nil)
    #expect(ShellText.quoted("a\(character)b") == nil)
  }

  @Test(arguments: ["a", "7", "11111111-aaaa-4bbb-8ccc-000000000001", "ses_A-1"])
  func `a plain word needs no quotes`(text: String) {
    #expect(ShellText.isPlainWord(text))
  }

  /// Nothing at all, an option, two words, letters that a shell may not know, and every character
  /// that some shell takes for more than itself.
  @Test(
    arguments: ["", "-", "-w", "--resume", "a b", "a\n", "ž", "漢"]
      + ##"!"#$%&'()*+,./:;<=>?@[\]^`{|}~"##.map { "a\($0)" })
  func `what a shell may take for more than a word is no plain one`(text: String) {
    #expect(!ShellText.isPlainWord(text))
  }

  @Test func `JSON on several lines stays as it is laid out`() {
    let text = "{\n  \"name\" : \"example\"\n}"

    #expect(ShellText.escapedJSON(text) == text)
  }

  @Test func `a character that takes two units of JSON is written as both`() {
    // It hides a letter in what looks like nothing.
    #expect(ShellText.escapedJSON("\"\u{E0061}\"") == #""\udb40\udc61""#)
  }
}
